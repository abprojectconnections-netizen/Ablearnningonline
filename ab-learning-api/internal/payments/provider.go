// Package payments implements checkout, payment tracking and webhook
// handling. It is gateway-agnostic: a Provider creates payments and verifies
// webhooks. SandboxProvider (no network) and StripeProvider (Stripe test
// mode only) exist. Live mode is deliberately not implemented — it needs
// explicit written approval first.
package payments

import (
	"net/http"
	"time"
)

// Event is a provider notification, already authenticated.
type Event struct {
	ID        string // unique per provider; used for idempotency
	Type      string // EventSucceeded | EventFailed
	OrderCode string
	// PaymentID is the gateway's charge id (Stripe payment_intent), kept so
	// the payment can be refunded later. Empty for the sandbox.
	PaymentID string
}

const (
	EventSucceeded = "payment.succeeded"
	EventFailed    = "payment.failed"
)

// Payment is what a provider returns for a new order: its own reference and,
// for hosted checkouts, the page the buyer must be sent to.
type Payment struct {
	Ref string
	URL string
}

// Provider is what a payment gateway adapter must offer.
type Provider interface {
	Name() string
	// CreatePayment registers a payment for an order (amount > 0, in THB).
	CreatePayment(orderCode string, amount float64) (Payment, error)
	// ParseWebhook authenticates the request (signature, freshness) and
	// returns the event, or an error if it must be rejected.
	ParseWebhook(h http.Header, body []byte, now time.Time) (Event, error)
}
