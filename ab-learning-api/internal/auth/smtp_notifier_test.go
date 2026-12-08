package auth

import (
	"bufio"
	"io"
	"mime"
	"mime/quotedprintable"
	"net"
	"net/mail"
	"strings"
	"sync"
	"testing"
	"time"
)

// fakeSMTP is a minimal SMTP server: enough of RFC 5321 for net/smtp,
// recording each message it accepts.
type fakeSMTP struct {
	ln       net.Listener
	mu       sync.Mutex
	messages []fakeMail
	rejectTo string
	stall    bool
}

type fakeMail struct {
	from, to string
	data     string
}

func startFakeSMTP(t *testing.T) *fakeSMTP {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	s := &fakeSMTP{ln: ln}
	t.Cleanup(func() { _ = ln.Close() })
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go s.serve(c)
		}
	}()
	return s
}

func (s *fakeSMTP) port() int { return s.ln.Addr().(*net.TCPAddr).Port }

func (s *fakeSMTP) serve(c net.Conn) {
	defer c.Close()
	if s.stall {
		time.Sleep(2 * time.Second)
		return
	}
	r := bufio.NewReader(c)
	say := func(line string) { _, _ = io.WriteString(c, line+"\r\n") }
	say("220 fake ESMTP")
	var m fakeMail
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			return
		}
		cmd := strings.ToUpper(strings.TrimSpace(line))
		switch {
		case strings.HasPrefix(cmd, "EHLO"), strings.HasPrefix(cmd, "HELO"):
			say("250-fake")
			say("250 8BITMIME")
		case strings.HasPrefix(cmd, "MAIL FROM:"):
			m = fakeMail{from: strings.TrimSpace(line[10:])}
			say("250 ok")
		case strings.HasPrefix(cmd, "RCPT TO:"):
			to := strings.TrimSpace(line[8:])
			if s.rejectTo != "" && strings.Contains(to, s.rejectTo) {
				say("550 no such user")
				continue
			}
			m.to = to
			say("250 ok")
		case cmd == "DATA":
			say("354 go ahead")
			var b strings.Builder
			for {
				l, err := r.ReadString('\n')
				if err != nil {
					return
				}
				if l == ".\r\n" {
					break
				}
				b.WriteString(l)
			}
			m.data = b.String()
			s.mu.Lock()
			s.messages = append(s.messages, m)
			s.mu.Unlock()
			say("250 queued")
		case cmd == "QUIT":
			say("221 bye")
			return
		default:
			say("250 ok")
		}
	}
}

func (s *fakeSMTP) last(t *testing.T) fakeMail {
	t.Helper()
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.messages) == 0 {
		t.Fatal("no message received")
	}
	return s.messages[len(s.messages)-1]
}

func notifierFor(t *testing.T, s *fakeSMTP) *SMTPNotifier {
	t.Helper()
	n, err := NewSMTPNotifier(SMTPConfig{
		Host: "127.0.0.1", Port: s.port(), From: "AB LEARNING <no-reply@ablearning.test>",
		PublicURL: "https://staging.example.com/", Timeout: time.Second,
	})
	if err != nil {
		t.Fatal(err)
	}
	return n
}

func decodedBody(t *testing.T, data string) string {
	t.Helper()
	msg, err := mail.ReadMessage(strings.NewReader(data))
	if err != nil {
		t.Fatalf("parse message: %v\n%s", err, data)
	}
	b, err := io.ReadAll(quotedprintable.NewReader(msg.Body))
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func TestSMTPNotifierSendsOTP(t *testing.T) {
	s := startFakeSMTP(t)
	if err := notifierFor(t, s).SendOTP("learner@example.com", "123456"); err != nil {
		t.Fatal(err)
	}
	m := s.last(t)
	if !strings.Contains(m.from, "no-reply@ablearning.test") || !strings.Contains(m.to, "learner@example.com") {
		t.Fatalf("envelope = %+v", m)
	}
	msg, _ := mail.ReadMessage(strings.NewReader(m.data))
	subject, err := new(mime.WordDecoder).DecodeHeader(msg.Header.Get("Subject"))
	if err != nil || !strings.Contains(subject, "Verification code") {
		t.Fatalf("subject = %q (%v)", subject, err)
	}
	if body := decodedBody(t, m.data); !strings.Contains(body, "123456") || !strings.Contains(body, "รหัสยืนยัน") {
		t.Fatalf("body = %q", body)
	}
}

func TestSMTPNotifierSendsResetLink(t *testing.T) {
	s := startFakeSMTP(t)
	if err := notifierFor(t, s).SendResetToken("learner@example.com", "abc123"); err != nil {
		t.Fatal(err)
	}
	body := decodedBody(t, s.last(t).data)
	if !strings.Contains(body, "https://staging.example.com/#/reset-password?token=abc123") {
		t.Fatalf("reset link missing: %q", body)
	}
}

func TestSMTPNotifierRefusesHeaderInjection(t *testing.T) {
	s := startFakeSMTP(t)
	n := notifierFor(t, s)
	for _, bad := range []string{"a@example.com\r\nBcc: x@evil.test", "not-an-address"} {
		if err := n.SendOTP(bad, "1"); err == nil {
			t.Errorf("recipient %q accepted", bad)
		}
	}
	if len(s.messages) != 0 {
		t.Fatalf("a message was sent: %+v", s.messages)
	}
}

func TestSMTPNotifierReportsServerErrors(t *testing.T) {
	s := startFakeSMTP(t)
	s.rejectTo = "nobody@"
	if err := notifierFor(t, s).SendOTP("nobody@example.com", "1"); err == nil {
		t.Fatal("rejected recipient reported as sent")
	}

	stalled := startFakeSMTP(t)
	stalled.stall = true
	start := time.Now()
	if err := notifierFor(t, stalled).SendOTP("a@example.com", "1"); err == nil {
		t.Fatal("stalled server reported as sent")
	}
	if time.Since(start) > 1900*time.Millisecond {
		t.Fatalf("timeout not applied: took %v", time.Since(start))
	}

	closed := startFakeSMTP(t)
	port := closed.port()
	_ = closed.ln.Close()
	n, _ := NewSMTPNotifier(SMTPConfig{Host: "127.0.0.1", Port: port, From: "x@example.com", PublicURL: "http://localhost:1"})
	if err := n.SendOTP("a@example.com", "1"); err == nil {
		t.Fatal("unreachable server reported as sent")
	}
}

func TestSMTPNotifierRequireTLS(t *testing.T) {
	s := startFakeSMTP(t) // offers no STARTTLS
	n, err := NewSMTPNotifier(SMTPConfig{Host: "127.0.0.1", Port: s.port(), From: "x@example.com",
		PublicURL: "https://a.example.com", RequireTLS: true, Timeout: time.Second})
	if err != nil {
		t.Fatal(err)
	}
	if err := n.SendOTP("a@example.com", "1"); err == nil || !strings.Contains(err.Error(), "STARTTLS") {
		t.Fatalf("plain server accepted with RequireTLS: %v", err)
	}
}

func TestNewSMTPNotifierValidates(t *testing.T) {
	good := SMTPConfig{Host: "mailpit", Port: 1025, From: "AB <no-reply@example.com>", PublicURL: "http://localhost:56901"}
	if _, err := NewSMTPNotifier(good); err != nil {
		t.Fatalf("valid config rejected: %v", err)
	}
	bad := []func(*SMTPConfig){
		func(c *SMTPConfig) { c.Host = "" },
		func(c *SMTPConfig) { c.Port = 0 },
		func(c *SMTPConfig) { c.From = "not an address" },
		func(c *SMTPConfig) { c.PublicURL = "staging.example.com" },
		func(c *SMTPConfig) { c.Username = "user" }, // credentials without TLS
	}
	for i, mutate := range bad {
		c := good
		mutate(&c)
		if _, err := NewSMTPNotifier(c); err == nil {
			t.Errorf("case %d accepted: %+v", i, c)
		}
	}
}
