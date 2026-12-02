package payments

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func stripeFor(t *testing.T, base string) *StripeProvider {
	t.Helper()
	p, err := NewStripeProvider(StripeConfig{
		SecretKey: "sk_test_abc", WebhookSecret: "whsec_test",
		SuccessURL: "http://app/#/learn?order={ORDER_CODE}", CancelURL: "http://app/#/home",
		BaseURL: base,
	})
	if err != nil {
		t.Fatal(err)
	}
	return p
}

func TestStripeRefusesLiveKeys(t *testing.T) {
	for _, key := range []string{"sk_live_abc", "rk_live_abc", "", "pk_test_abc"} {
		_, err := NewStripeProvider(StripeConfig{SecretKey: key, WebhookSecret: "whsec_x", SuccessURL: "a", CancelURL: "b"})
		if !errors.Is(err, ErrLiveKey) {
			t.Errorf("key %q: got %v, want ErrLiveKey", key, err)
		}
	}
	if _, err := NewStripeProvider(StripeConfig{SecretKey: "sk_test_x", WebhookSecret: "nope", SuccessURL: "a", CancelURL: "b"}); err == nil {
		t.Error("a webhook secret without whsec_ must be refused")
	}
}

func TestStripeCreatesCheckoutSession(t *testing.T) {
	var calls atomic.Int32
	var got url.Values
	var headers http.Header
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		if r.URL.Path != "/v1/checkout/sessions" || r.Method != http.MethodPost {
			http.Error(w, "unexpected", http.StatusNotFound)
			return
		}
		b, _ := io.ReadAll(r.Body)
		got, _ = url.ParseQuery(string(b))
		headers = r.Header.Clone()
		_, _ = w.Write([]byte(`{"id":"cs_test_1","url":"https://checkout.stripe.com/c/pay/cs_test_1","livemode":false}`))
	}))
	defer srv.Close()

	pay, err := stripeFor(t, srv.URL).CreatePayment("AB-001", 1590.5)
	if err != nil {
		t.Fatal(err)
	}
	if pay.Ref != "cs_test_1" || !strings.HasPrefix(pay.URL, "https://checkout.stripe.com/") {
		t.Fatalf("payment = %+v", pay)
	}
	checks := map[string]string{
		"mode":                                   "payment",
		"client_reference_id":                    "AB-001",
		"metadata[order_code]":                   "AB-001",
		"line_items[0][price_data][currency]":    "thb",
		"line_items[0][price_data][unit_amount]": "159050",
		"success_url":                            "http://app/#/learn?order=AB-001",
	}
	for k, want := range checks {
		if got.Get(k) != want {
			t.Errorf("%s = %q, want %q", k, got.Get(k), want)
		}
	}
	if headers.Get("Authorization") != "Bearer sk_test_abc" || headers.Get("Idempotency-Key") != "checkout-AB-001" {
		t.Errorf("headers: %v", headers)
	}
	if _, err := stripeFor(t, srv.URL).CreatePayment("AB-002", 0); err == nil || calls.Load() != 1 {
		t.Error("a zero amount must fail before calling Stripe")
	}
}

func TestStripeErrorsAndLiveSessions(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.Contains(r.Header.Get("Idempotency-Key"), "LIVE") {
			_, _ = w.Write([]byte(`{"id":"cs_live_1","url":"https://x","livemode":true}`))
			return
		}
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`{"error":{"message":"Amount must be at least ฿10.00 thb"}}`))
	}))
	defer srv.Close()
	p := stripeFor(t, srv.URL)
	if _, err := p.CreatePayment("AB-1", 5); err == nil || !strings.Contains(err.Error(), "at least") {
		t.Errorf("stripe error message lost: %v", err)
	}
	if _, err := p.CreatePayment("LIVE", 50); err == nil {
		t.Error("a live-mode session must be refused")
	}
}

func stripeEvent(id, typ, status string, live bool) []byte {
	b, _ := json.Marshal(map[string]any{
		"id": id, "type": typ, "livemode": live,
		"data": map[string]any{"object": map[string]any{
			"client_reference_id": "AB-9", "payment_status": status,
			"metadata": map[string]string{"order_code": "AB-9"},
		}},
	})
	return b
}

func TestStripeWebhook(t *testing.T) {
	p := stripeFor(t, "http://unused")
	now := time.Unix(1_800_000_000, 0)
	parse := func(body []byte, sig string) (Event, error) {
		h := http.Header{}
		h.Set(StripeSignatureHeader, sig)
		return p.ParseWebhook(h, body, now)
	}

	paid := stripeEvent("evt_1", "checkout.session.completed", "paid", false)
	ev, err := parse(paid, p.Sign(paid, now))
	if err != nil || ev != (Event{ID: "evt_1", Type: EventSucceeded, OrderCode: "AB-9"}) {
		t.Fatalf("paid: %+v %v", ev, err)
	}
	// Stripe may send several v1 signatures during secret rotation.
	if _, err := parse(paid, "v1=deadbeef,"+p.Sign(paid, now)); err != nil {
		t.Errorf("second v1 signature should be accepted: %v", err)
	}

	cases := []struct {
		name string
		body []byte
		want string
	}{
		{"async ok", stripeEvent("e2", "checkout.session.async_payment_succeeded", "paid", false), EventSucceeded},
		{"async failed", stripeEvent("e3", "checkout.session.async_payment_failed", "unpaid", false), EventFailed},
		{"expired", stripeEvent("e4", "checkout.session.expired", "unpaid", false), EventFailed},
	}
	for _, c := range cases {
		ev, err := parse(c.body, p.Sign(c.body, now))
		if err != nil || ev.Type != c.want {
			t.Errorf("%s: %+v %v", c.name, ev, err)
		}
	}

	unpaid := stripeEvent("e5", "checkout.session.completed", "unpaid", false)
	if _, err := parse(unpaid, p.Sign(unpaid, now)); !errors.Is(err, ErrIgnoredEvent) {
		t.Errorf("completed but unpaid must wait: %v", err)
	}
	other := stripeEvent("e6", "customer.created", "", false)
	if _, err := parse(other, p.Sign(other, now)); !errors.Is(err, ErrIgnoredEvent) {
		t.Errorf("unrelated event must be ignored: %v", err)
	}
	live := stripeEvent("e7", "checkout.session.completed", "paid", true)
	if _, err := parse(live, p.Sign(live, now)); !errors.Is(err, ErrInvalidRequest) {
		t.Errorf("live event must be refused: %v", err)
	}
	if _, err := parse(paid, p.Sign(paid, now.Add(-10*time.Minute))); !errors.Is(err, ErrStaleEvent) {
		t.Errorf("old event: %v", err)
	}
	if _, err := parse(paid, p.Sign([]byte("tampered"), now)); !errors.Is(err, ErrBadSignature) {
		t.Errorf("bad signature: %v", err)
	}
	if _, err := parse(paid, ""); !errors.Is(err, ErrBadSignature) {
		t.Errorf("missing signature: %v", err)
	}
}

// End to end through the service: checkout returns the hosted page, the
// signed webhook marks the order paid, and ignored events change nothing.
func TestStripeCheckoutAndWebhookThroughService(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"id":"cs_test_9","url":"https://checkout.stripe.com/c/pay/cs_test_9"}`))
	}))
	defer srv.Close()
	p := stripeFor(t, srv.URL)
	repo := newFakeRepo()
	svc := NewService(repo, p)
	now := time.Unix(1_800_000_000, 0)
	svc.now = func() time.Time { return now }
	ctx := context.Background()

	o, err := svc.Checkout(ctx, 1, "key-stripe-1", CheckoutRequest{CourseIDs: []int64{1}, Method: "card"})
	if err != nil {
		t.Fatal(err)
	}
	if o.Status != "pending" || o.PaymentURL != "https://checkout.stripe.com/c/pay/cs_test_9" {
		t.Fatalf("order = %+v", o)
	}

	send := func(id, typ, status string) bool {
		b, _ := json.Marshal(map[string]any{"id": id, "type": typ, "data": map[string]any{"object": map[string]any{
			"payment_status": status, "metadata": map[string]string{"order_code": o.Code},
		}}})
		h := http.Header{}
		h.Set(StripeSignatureHeader, p.Sign(b, now))
		applied, err := svc.HandleWebhook(ctx, h, b)
		if err != nil {
			t.Fatalf("%s: %v", typ, err)
		}
		return applied
	}
	if send("evt_a", "checkout.session.completed", "unpaid") {
		t.Fatal("unpaid completion must not be applied")
	}
	if !send("evt_b", "checkout.session.async_payment_succeeded", "paid") {
		t.Fatal("payment success not applied")
	}
	got, _ := svc.GetOrder(ctx, 1, o.Code)
	if got.Status != "paid" || !repo.owned[1] {
		t.Fatalf("after webhook: %+v", got)
	}
}

func TestStripeRefund(t *testing.T) {
	var got url.Values
	var key string
	status := "succeeded"
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/v1/refunds" {
			http.NotFound(w, r)
			return
		}
		b, _ := io.ReadAll(r.Body)
		got, _ = url.ParseQuery(string(b))
		key = r.Header.Get("Idempotency-Key")
		_, _ = w.Write([]byte(`{"id":"re_test_1","status":"` + status + `"}`))
	}))
	defer srv.Close()
	p := stripeFor(t, srv.URL)

	ref, err := p.Refund("pi_test_1", 250.25, "refund-7")
	if err != nil || ref != "re_test_1" {
		t.Fatalf("refund: %q %v", ref, err)
	}
	if got.Get("payment_intent") != "pi_test_1" || got.Get("amount") != "25025" || key != "refund-7" {
		t.Fatalf("request: %v key %q", got, key)
	}
	status = "failed"
	if _, err := p.Refund("pi_test_1", 10, "refund-8"); err == nil {
		t.Fatal("a failed Stripe refund must be an error")
	}
	if _, err := p.Refund("", 10, "refund-9"); !errors.Is(err, ErrInvalidRequest) {
		t.Fatalf("missing payment id: %v", err)
	}
}

func TestRefundAtGatewayRouting(t *testing.T) {
	ctx := context.Background()
	sandbox := NewService(newFakeRepo(), NewSandboxProvider("secret"))
	if ref, err := sandbox.RefundAtGateway(ctx, "sandbox", "", 100, "refund-1"); err != nil || ref != "sbx_rf_refund-1" {
		t.Fatalf("sandbox refund: %q %v", ref, err)
	}
	// A Stripe payment cannot be refunded by a server running the sandbox.
	if _, err := sandbox.RefundAtGateway(ctx, "stripe", "pi_1", 100, "refund-2"); !errors.Is(err, ErrGatewayUnavailable) {
		t.Fatalf("stripe on a sandbox server: %v", err)
	}

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"id":"re_test_2","status":"pending"}`))
	}))
	defer srv.Close()
	stripe := NewService(newFakeRepo(), stripeFor(t, srv.URL))
	if ref, err := stripe.RefundAtGateway(ctx, "stripe", "pi_2", 100, "refund-3"); err != nil || ref != "re_test_2" {
		t.Fatalf("stripe refund: %q %v", ref, err)
	}
	if ref, err := stripe.RefundAtGateway(ctx, "sandbox", "", 100, "refund-4"); err != nil || ref == "" {
		t.Fatalf("old sandbox payment on a Stripe server: %q %v", ref, err)
	}
}

func TestStripeWebhookKeepsPaymentIntent(t *testing.T) {
	p := stripeFor(t, "http://unused")
	now := time.Unix(1_800_000_000, 0)
	b, _ := json.Marshal(map[string]any{"id": "evt_pi", "type": "checkout.session.completed", "data": map[string]any{
		"object": map[string]any{"payment_status": "paid", "payment_intent": "pi_test_7", "client_reference_id": "AB-7"},
	}})
	h := http.Header{}
	h.Set(StripeSignatureHeader, p.Sign(b, now))
	ev, err := p.ParseWebhook(h, b, now)
	if err != nil || ev.PaymentID != "pi_test_7" || ev.OrderCode != "AB-7" {
		t.Fatalf("event = %+v, %v", ev, err)
	}
}
