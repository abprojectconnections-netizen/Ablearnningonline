package payouts

import (
	"context"
	"fmt"
	"strings"
	"time"
	"unicode/utf8"
)

type Service struct {
	store      Store
	feePercent func(ctx context.Context) int
	now        func() time.Time
}

// NewService takes the platform fee from the admin setting
// (settings "platform_fee_percent"), read at the time of each run.
func NewService(store Store, feePercent func(ctx context.Context) int) *Service {
	return &Service{store: store, feePercent: feePercent, now: time.Now}
}

func invalid(msg string) error { return fmt.Errorf("%w: %s", ErrInvalid, msg) }

// Run calculates payouts for a finished period. Instructors who already
// have a payout overlapping it are skipped, so re-running is harmless.
func (s *Service) Run(ctx context.Context, adminID int64, in RunRequest) (RunResult, error) {
	start, err1 := time.Parse(time.DateOnly, strings.TrimSpace(in.PeriodStart))
	end, err2 := time.Parse(time.DateOnly, strings.TrimSpace(in.PeriodEnd))
	if err1 != nil || err2 != nil {
		return RunResult{}, invalid("period_start and period_end must be YYYY-MM-DD")
	}
	if end.Before(start) {
		return RunResult{}, invalid("period_end is before period_start")
	}
	if end.Sub(start) > (MaxPeriodDays-1)*24*time.Hour {
		return RunResult{}, invalid(fmt.Sprintf("a period can be at most %d days", MaxPeriodDays))
	}
	today := s.now().UTC().Truncate(24 * time.Hour)
	if !end.Before(today) {
		return RunResult{}, invalid("the period must have ended (period_end before today)")
	}
	fee := s.feePercent(ctx)
	if fee < 0 || fee > 90 {
		return RunResult{}, invalid("platform fee setting is out of range")
	}
	return s.store.Run(ctx, adminID, start, end, fee)
}

func (s *Service) List(ctx context.Context, status string, limit int) ([]Payout, error) {
	switch status {
	case "", "pending", "paid":
	default:
		return nil, invalid("status must be pending or paid")
	}
	if limit <= 0 || limit > 200 {
		limit = 100
	}
	return s.store.List(ctx, status, limit)
}

// MarkPaid records the transfer reference (bank slip number etc.).
func (s *Service) MarkPaid(ctx context.Context, adminID, id int64, in MarkPaidRequest) (Payout, error) {
	ref := strings.TrimSpace(in.Reference)
	if n := utf8.RuneCountInString(ref); n < 3 || n > 100 {
		return Payout{}, invalid("a transfer reference of 3-100 characters is required")
	}
	return s.store.MarkPaid(ctx, adminID, id, ref)
}
