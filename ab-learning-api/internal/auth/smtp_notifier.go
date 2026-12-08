package auth

import (
	"bytes"
	"crypto/rand"
	"crypto/tls"
	"encoding/hex"
	"errors"
	"fmt"
	"mime"
	"mime/quotedprintable"
	"net"
	"net/mail"
	"net/smtp"
	"net/url"
	"strings"
	"time"
)

// SMTPConfig configures e-mail delivery of OTP codes and reset links.
// Locally and on staging it points at Mailpit, which keeps every message in
// its inbox UI and delivers nothing; production uses a real provider.
type SMTPConfig struct {
	Host     string // e.g. mailpit, smtp.provider.com
	Port     int    // 1025 (Mailpit) or 587 (STARTTLS)
	Username string // empty: no AUTH (Mailpit)
	Password string
	From     string // "AB LEARNING <no-reply@example.com>"
	// PublicURL is the web app origin used in the reset link.
	PublicURL string
	// RequireTLS refuses to send unless the server offers STARTTLS
	// (set for real providers; Mailpit on a private network has none).
	RequireTLS bool
	Timeout    time.Duration
}

// SMTPNotifier sends plain-text UTF-8 e-mails over SMTP.
type SMTPNotifier struct {
	cfg  SMTPConfig
	from *mail.Address
}

// NewSMTPNotifier validates the configuration up front so a bad setting
// stops start-up instead of failing on the first sign-up.
func NewSMTPNotifier(cfg SMTPConfig) (*SMTPNotifier, error) {
	if cfg.Host == "" || cfg.Port <= 0 || cfg.Port > 65535 {
		return nil, errors.New("SMTP_HOST and a valid SMTP_PORT are required for AUTH_DELIVERY=smtp")
	}
	from, err := mail.ParseAddress(cfg.From)
	if err != nil {
		return nil, fmt.Errorf("SMTP_FROM: %w", err)
	}
	u, err := url.Parse(cfg.PublicURL)
	if err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Host == "" {
		return nil, errors.New("APP_PUBLIC_URL must be the web app origin, e.g. https://staging.example.com")
	}
	if cfg.Username != "" && !cfg.RequireTLS {
		return nil, errors.New("SMTP credentials are only sent over TLS: set SMTP_REQUIRE_TLS=true")
	}
	if cfg.Timeout <= 0 {
		cfg.Timeout = 15 * time.Second
	}
	cfg.PublicURL = strings.TrimRight(cfg.PublicURL, "/")
	return &SMTPNotifier{cfg: cfg, from: from}, nil
}

func (n *SMTPNotifier) SendOTP(email, code string) error {
	body := fmt.Sprintf("รหัสยืนยันของคุณคือ %s\nรหัสนี้ใช้ได้ภายใน 10 นาที หากคุณไม่ได้ขอรหัสนี้ ไม่ต้องดำเนินการใด ๆ\n\n"+
		"Your AB LEARNING verification code is %s\nIt expires in 10 minutes. If you did not request it, ignore this e-mail.\n", code, code)
	return n.send(email, "รหัสยืนยัน AB LEARNING / Verification code", body)
}

func (n *SMTPNotifier) SendResetToken(email, token string) error {
	link := n.cfg.PublicURL + "/#/reset-password?token=" + url.QueryEscape(token)
	body := fmt.Sprintf("ตั้งรหัสผ่านใหม่ได้ที่ลิงก์นี้ (ใช้ได้ครั้งเดียว ภายใน 1 ชั่วโมง):\n%s\n\n"+
		"Reset your AB LEARNING password (single use, valid for 1 hour):\n%s\n\n"+
		"หากคุณไม่ได้ขอ ไม่ต้องดำเนินการใด ๆ / If you did not ask for this, ignore this e-mail.\n", link, link)
	return n.send(email, "ตั้งรหัสผ่านใหม่ AB LEARNING / Reset your password", body)
}

// buildMessage returns the RFC 5322 message. Recipient and subject are
// checked for CR/LF so no header can be injected.
func (n *SMTPNotifier) buildMessage(to *mail.Address, subject, body string) ([]byte, error) {
	if strings.ContainsAny(subject, "\r\n") {
		return nil, errors.New("subject contains a line break")
	}
	var qp bytes.Buffer
	w := quotedprintable.NewWriter(&qp)
	if _, err := w.Write([]byte(strings.ReplaceAll(body, "\n", "\r\n"))); err != nil {
		return nil, err
	}
	if err := w.Close(); err != nil {
		return nil, err
	}
	id := make([]byte, 12)
	if _, err := rand.Read(id); err != nil {
		return nil, err
	}
	domain := n.from.Address[strings.LastIndex(n.from.Address, "@")+1:]
	var msg bytes.Buffer
	fmt.Fprintf(&msg, "From: %s\r\n", n.from.String())
	fmt.Fprintf(&msg, "To: %s\r\n", to.String())
	fmt.Fprintf(&msg, "Subject: %s\r\n", mime.BEncoding.Encode("UTF-8", subject))
	fmt.Fprintf(&msg, "Date: %s\r\n", time.Now().UTC().Format(time.RFC1123Z))
	fmt.Fprintf(&msg, "Message-ID: <%s@%s>\r\n", hex.EncodeToString(id), domain)
	msg.WriteString("MIME-Version: 1.0\r\nContent-Type: text/plain; charset=UTF-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\n")
	msg.Write(qp.Bytes())
	return msg.Bytes(), nil
}

func (n *SMTPNotifier) send(email, subject, body string) error {
	if strings.ContainsAny(email, "\r\n") {
		return errors.New("recipient contains a line break")
	}
	to, err := mail.ParseAddress(email)
	if err != nil {
		return fmt.Errorf("recipient: %w", err)
	}
	msg, err := n.buildMessage(to, subject, body)
	if err != nil {
		return err
	}

	addr := net.JoinHostPort(n.cfg.Host, fmt.Sprint(n.cfg.Port))
	conn, err := net.DialTimeout("tcp", addr, n.cfg.Timeout)
	if err != nil {
		return fmt.Errorf("smtp dial: %w", err)
	}
	// One deadline for the whole conversation: a stuck server cannot hold
	// the sign-up request forever.
	_ = conn.SetDeadline(time.Now().Add(n.cfg.Timeout))
	c, err := smtp.NewClient(conn, n.cfg.Host)
	if err != nil {
		_ = conn.Close()
		return fmt.Errorf("smtp hello: %w", err)
	}
	defer c.Close()

	if ok, _ := c.Extension("STARTTLS"); ok {
		if err := c.StartTLS(&tls.Config{ServerName: n.cfg.Host, MinVersion: tls.VersionTLS12}); err != nil {
			return fmt.Errorf("smtp starttls: %w", err)
		}
	} else if n.cfg.RequireTLS {
		return errors.New("smtp server does not offer STARTTLS and SMTP_REQUIRE_TLS is set")
	}
	if n.cfg.Username != "" {
		if err := c.Auth(smtp.PlainAuth("", n.cfg.Username, n.cfg.Password, n.cfg.Host)); err != nil {
			return fmt.Errorf("smtp auth: %w", err)
		}
	}
	if err := c.Mail(n.from.Address); err != nil {
		return fmt.Errorf("smtp mail from: %w", err)
	}
	if err := c.Rcpt(to.Address); err != nil {
		return fmt.Errorf("smtp rcpt: %w", err)
	}
	wc, err := c.Data()
	if err != nil {
		return fmt.Errorf("smtp data: %w", err)
	}
	if _, err := wc.Write(msg); err != nil {
		return fmt.Errorf("smtp write: %w", err)
	}
	if err := wc.Close(); err != nil {
		return fmt.Errorf("smtp end data: %w", err)
	}
	return c.Quit()
}
