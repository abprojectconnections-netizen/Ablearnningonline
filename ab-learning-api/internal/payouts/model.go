// Package payouts calculates what each instructor earned in a period and
// records when the platform paid it. Money is transferred outside the
// system (bank transfer); this package keeps the ledger and the audit trail.
package payouts

import (
	"errors"
	"time"
)

var (
	ErrInvalid  = errors.New("invalid payout request")
	ErrNotFound = errors.New("payout not found")
	ErrState    = errors.New("payout is already paid")
	ErrBusy     = errors.New("another payout run is in progress")
)

// MaxPeriodDays keeps a run to about one quarter.
const MaxPeriodDays = 93

type Payout struct {
	ID             int64   `json:"id"`
	InstructorID   int64   `json:"instructor_id"`
	InstructorName string  `json:"instructor_name"`
	PeriodStart    string  `json:"period_start"`
	PeriodEnd      string  `json:"period_end"`
	Gross          float64 `json:"gross_amount"`
	PlatformFee    float64 `json:"platform_fee"`
	Net            float64 `json:"net_amount"`
	// Adjustment is the clawback deducted (already subtracted from Net).
	Adjustment float64    `json:"adjustment_amount"`
	Status     string     `json:"status"`
	PaidAt     *time.Time `json:"paid_at,omitempty"`
	Reference  string     `json:"reference,omitempty"`
}

type RunRequest struct {
	PeriodStart string `json:"period_start"` // YYYY-MM-DD, inclusive
	PeriodEnd   string `json:"period_end"`   // YYYY-MM-DD, inclusive
}

type RunResult struct {
	Created []Payout `json:"created"`
	Skipped int      `json:"skipped"` // instructors whose period overlaps an existing payout
	// ClawbacksFound counts earlier payouts found to be short because of
	// refunds made after they were calculated.
	ClawbacksFound int `json:"clawbacks_found"`
	FeePercent     int `json:"fee_percent"`
}

type MarkPaidRequest struct {
	Reference string `json:"reference"`
}

// Earning is one instructor's revenue in a period before the platform fee.
type Earning struct {
	InstructorID int64
	UserID       int64
	Gross        float64
}
