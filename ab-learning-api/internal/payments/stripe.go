package payments

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

// StripeSignatureHeader is Stripe's webhook signature header:
// "t=<unix seconds>,v1=<hex hmac-sha256 of "<t>.<body>">[,v1=...]".
const StripeSignatureHeader = "Stripe-Signature"

// ErrIgnoredEvent marks an authentic webhook this platform does not act on
// (for example a session completed with an asynchronous method still
// pending). It is answered 200 so Stripe does not retry it.
var ErrIgnoredEvent = errors.New("webhook event ignored")

// ErrLiveKey is returned for any key that is not a Stripe test-mode key.
var ErrLiveKey = errors.New("only Stripe test-mode keys (sk_test_ / rk_test_) are accepted")

// StripeProvider creates Stripe Checkout Sessions in TEST MODE and verifies
// Stripe webhooks. A live key is refused at construction, so it cannot
// move real money.
type StripeProvider struct {
	secretKey     string
	webhookSecret []byte
	successURL    string // may contain {ORDER_CODE}
	cancelURL     string
	baseURL       string
	client        *http.Client
	tolerance     time.Duration
}

type StripeConfig struct {
	SecretKey     string // sk_test_... or rk_test_...
	WebhookSecret string // whsec_...
	SuccessURL    string
	CancelURL     string
	BaseURL       string // tests only; default https://api.stripe.com
	Client        *http.Client
}

func IsStripeTestKey(key string) bool {
	return strings.HasPrefix(key, "sk_test_") || strings.HasPrefix(key, "rk_test_")
}

func NewStripeProvider(c StripeConfig) (*StripeProvider, error) {
	if !IsStripeTestKey(c.SecretKey) {
		return nil, ErrLiveKey
	}
	if !strings.HasPrefix(c.WebhookSecret, "whsec_") {
		return nil, errors.New("STRIPE_WEBHOOK_SECRET must be a Stripe webhook signing secret (whsec_...)")
	}
	if c.SuccessURL == "" || c.CancelURL == "" {
		return nil, errors.New("stripe success and cancel URLs are required")
	}
	if c.BaseURL == "" {
		c.BaseURL = "https://api.stripe.com"
	}
	if c.Client == nil {
		c.Client = &http.Client{Timeout: 15 * time.Second}
	}
	return &StripeProvider{
		secretKey: c.SecretKey, webhookSecret: []byte(c.WebhookSecret),
		successURL: c.SuccessURL, cancelURL: c.CancelURL,
		baseURL: strings.TrimRight(c.BaseURL, "/"), client: c.Client, tolerance: 5 * time.Minute,
	}, nil
}

func (p *StripeProvider) Name() string { return "stripe" }

// CreatePayment opens a Checkout Session for the order total in THB.
// The order code travels as client_reference_id and metadata, and is the
// idempotency key, so a retried call never creates a second session.
func (p *StripeProvider) CreatePayment(orderCode string, amount float64) (Payment, error) {
	satang := int64(math.Round(amount * 100))
	if satang <= 0 {
		return Payment{}, fmt.Errorf("%w: amount must be positive", ErrInvalidRequest)
	}
	sub := func(u string) string { return strings.ReplaceAll(u, "{ORDER_CODE}", url.QueryEscape(orderCode)) }
	form := url.Values{
		"mode":                                          {"payment"},
		"client_reference_id":                           {orderCode},
		"metadata[order_code]":                          {orderCode},
		"success_url":                                   {sub(p.successURL)},
		"cancel_url":                                    {sub(p.cancelURL)},
		"line_items[0][quantity]":                       {"1"},
		"line_items[0][price_data][currency]":           {"thb"},
		"line_items[0][price_data][unit_amount]":        {strconv.FormatInt(satang, 10)},
		"line_items[0][price_data][product_data][name]": {"AB LEARNING order " + orderCode},
		"payment_intent_data[metadata][order_code]":     {orderCode},
	}
	var s struct {
		ID       string `json:"id"`
		URL      string `json:"url"`
		Livemode bool   `json:"livemode"`
	}
	if err := p.post("/v1/checkout/sessions", form, "checkout-"+orderCode, &s); err != nil {
		return Payment{}, err
	}
	if s.ID == "" || s.URL == "" {
		return Payment{}, errors.New("stripe: unexpected checkout session response")
	}
	if s.Livemode {
		return Payment{}, errors.New("stripe: refused a live-mode session")
	}
	return Payment{Ref: s.ID, URL: s.URL}, nil
}

func (p *StripeProvider) mac(t string, body []byte) string {
	m := hmac.New(sha256.New, p.webhookSecret)
	m.Write([]byte(t))
	m.Write([]byte("."))
	m.Write(body)
	return hex.EncodeToString(m.Sum(nil))
}

// Sign builds a Stripe-Signature value; used by tests and local tooling.
func (p *StripeProvider) Sign(body []byte, ts time.Time) string {
	t := strconv.FormatInt(ts.Unix(), 10)
	return "t=" + t + ",v1=" + p.mac(t, body)
}

// ParseWebhook verifies the signature and timestamp before reading the
// body, then maps Checkout Session events to payment results.
func (p *StripeProvider) ParseWebhook(h http.Header, body []byte, now time.Time) (Event, error) {
	var t string
	var sigs []string
	for _, part := range strings.Split(h.Get(StripeSignatureHeader), ",") {
		k, v, ok := strings.Cut(strings.TrimSpace(part), "=")
		if !ok {
			continue
		}
		switch k {
		case "t":
			t = v
		case "v1":
			sigs = append(sigs, v)
		}
	}
	if t == "" || len(sigs) == 0 {
		return Event{}, ErrBadSignature
	}
	want := []byte(p.mac(t, body))
	valid := false
	for _, s := range sigs {
		if hmac.Equal([]byte(s), want) {
			valid = true
		}
	}
	if !valid {
		return Event{}, ErrBadSignature
	}
	secs, err := strconv.ParseInt(t, 10, 64)
	if err != nil {
		return Event{}, ErrBadSignature
	}
	if age := now.Sub(time.Unix(secs, 0)); age > p.tolerance || age < -p.tolerance {
		return Event{}, ErrStaleEvent
	}

	var ev struct {
		ID       string `json:"id"`
		Type     string `json:"type"`
		Livemode bool   `json:"livemode"`
		Data     struct {
			Object struct {
				ClientReferenceID string            `json:"client_reference_id"`
				PaymentIntent     string            `json:"payment_intent"`
				PaymentStatus     string            `json:"payment_status"`
				Metadata          map[string]string `json:"metadata"`
			} `json:"object"`
		} `json:"data"`
	}
	if err := json.Unmarshal(body, &ev); err != nil {
		return Event{}, fmt.Errorf("%w: malformed webhook body", ErrInvalidRequest)
	}
	if ev.Livemode {
		return Event{}, fmt.Errorf("%w: live-mode event refused", ErrInvalidRequest)
	}
	obj := ev.Data.Object
	code := obj.Metadata["order_code"]
	if code == "" {
		code = obj.ClientReferenceID
	}
	var typ string
	switch ev.Type {
	case "checkout.session.completed":
		if obj.PaymentStatus != "paid" {
			return Event{}, ErrIgnoredEvent // async method: wait for the result event
		}
		typ = EventSucceeded
	case "checkout.session.async_payment_succeeded":
		typ = EventSucceeded
	case "checkout.session.async_payment_failed", "checkout.session.expired":
		typ = EventFailed
	default:
		return Event{}, ErrIgnoredEvent
	}
	if ev.ID == "" || code == "" {
		return Event{}, fmt.Errorf("%w: webhook missing event id or order code", ErrInvalidRequest)
	}
	return Event{ID: ev.ID, Type: typ, OrderCode: code, PaymentID: obj.PaymentIntent}, nil
}

// Refund returns money for a Stripe payment_intent, in THB. The key makes a
// retried call return the same refund instead of refunding twice.
// Stripe answers "pending" for some methods; that is treated as accepted.
func (p *StripeProvider) Refund(paymentIntent string, amount float64, key string) (string, error) {
	satang := int64(math.Round(amount * 100))
	if paymentIntent == "" || satang <= 0 {
		return "", fmt.Errorf("%w: refund needs a payment id and a positive amount", ErrInvalidRequest)
	}
	form := url.Values{
		"payment_intent":    {paymentIntent},
		"amount":            {strconv.FormatInt(satang, 10)},
		"metadata[ref_key]": {key},
	}
	var out struct {
		ID     string `json:"id"`
		Status string `json:"status"`
	}
	if err := p.post("/v1/refunds", form, key, &out); err != nil {
		return "", err
	}
	switch out.Status {
	case "succeeded", "pending", "requires_action":
		return out.ID, nil
	default:
		return "", fmt.Errorf("stripe: refund %s is %s", out.ID, out.Status)
	}
}

// post sends a form request to Stripe and decodes a 200 answer into out.
func (p *StripeProvider) post(path string, form url.Values, idemKey string, out any) error {
	req, err := http.NewRequest(http.MethodPost, p.baseURL+path, strings.NewReader(form.Encode()))
	if err != nil {
		return err
	}
	req.Header.Set("Authorization", "Bearer "+p.secretKey)
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("Idempotency-Key", idemKey)
	resp, err := p.client.Do(req)
	if err != nil {
		return fmt.Errorf("stripe: %w", err)
	}
	defer func() { _ = resp.Body.Close() }()
	body, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if resp.StatusCode != http.StatusOK {
		var e struct {
			Error struct {
				Message string `json:"message"`
			} `json:"error"`
		}
		_ = json.Unmarshal(body, &e)
		return fmt.Errorf("stripe: status %d: %s", resp.StatusCode, e.Error.Message)
	}
	if err := json.Unmarshal(body, out); err != nil {
		return errors.New("stripe: unexpected response")
	}
	return nil
}
