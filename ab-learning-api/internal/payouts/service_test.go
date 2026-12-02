package payouts

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/ablearning/api/internal/platform"
)

type fakeStore struct {
	runs []string
	fee  int
}

func (f *fakeStore) Run(_ context.Context, _ int64, s, e time.Time, fee int) (RunResult, error) {
	f.runs = append(f.runs, s.Format(time.DateOnly)+".."+e.Format(time.DateOnly))
	f.fee = fee
	return RunResult{Created: []Payout{}, FeePercent: fee}, nil
}
func (f *fakeStore) List(context.Context, string, int) ([]Payout, error) { return []Payout{}, nil }
func (f *fakeStore) MarkPaid(_ context.Context, _, id int64, ref string) (Payout, error) {
	return Payout{ID: id, Status: "paid", Reference: ref}, nil
}

func newSvc(store Store, fee int) *Service {
	s := NewService(store, func(context.Context) int { return fee })
	s.now = func() time.Time { return time.Date(2026, 12, 2, 9, 0, 0, 0, time.UTC) }
	return s
}

func TestRunValidation(t *testing.T) {
	ctx := context.Background()
	store := &fakeStore{}
	svc := newSvc(store, 25)
	bad := []RunRequest{
		{PeriodStart: "2026-11-01", PeriodEnd: "nope"},
		{PeriodStart: "2026-11-30", PeriodEnd: "2026-11-01"},
		{PeriodStart: "2026-11-01", PeriodEnd: "2026-12-02"}, // not finished yet
		{PeriodStart: "2026-01-01", PeriodEnd: "2026-06-30"}, // too long
	}
	for _, in := range bad {
		if _, err := svc.Run(ctx, 1, in); !errors.Is(err, ErrInvalid) {
			t.Errorf("%+v: %v", in, err)
		}
	}
	res, err := svc.Run(ctx, 1, RunRequest{PeriodStart: "2026-11-01", PeriodEnd: "2026-11-30"})
	if err != nil || res.FeePercent != 25 || store.runs[0] != "2026-11-01..2026-11-30" {
		t.Fatalf("run: %+v %v %v", res, err, store.runs)
	}
	if _, err := newSvc(store, 95).Run(ctx, 1, RunRequest{PeriodStart: "2026-11-01", PeriodEnd: "2026-11-30"}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("fee out of range: %v", err)
	}
	if _, err := svc.List(ctx, "weird", 10); !errors.Is(err, ErrInvalid) {
		t.Fatalf("bad status: %v", err)
	}
	if _, err := svc.MarkPaid(ctx, 1, 2, MarkPaidRequest{Reference: strings.Repeat("x", 101)}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("long reference: %v", err)
	}
	if p, err := svc.MarkPaid(ctx, 1, 2, MarkPaidRequest{Reference: "  SCB-778  "}); err != nil || p.Reference != "SCB-778" {
		t.Fatalf("reference trimmed: %+v %v", p, err)
	}
}

type fakeVerifier struct{}

func (fakeVerifier) Verify(tok string) (int64, string, error) {
	switch tok {
	case "admin":
		return 1, "ADMIN", nil
	case "instructor":
		return 2, "INSTRUCTOR", nil
	}
	return 0, "", errors.New("bad token")
}

func TestHTTPAdminOnly(t *testing.T) {
	mux := http.NewServeMux()
	NewHandler(newSvc(&fakeStore{}, 20)).RegisterRoutes(mux, platform.RequireAuth(fakeVerifier{}))
	do := func(method, path, token, body string) int {
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+token)
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec.Code
	}
	if got := do("GET", "/api/v1/admin/payouts", "instructor", ""); got != http.StatusForbidden {
		t.Errorf("instructor list: %d", got)
	}
	if got := do("GET", "/api/v1/admin/payouts?status=pending", "admin", ""); got != http.StatusOK {
		t.Errorf("admin list: %d", got)
	}
	if got := do("POST", "/api/v1/admin/payouts/run", "admin", `{"period_start":"2026-11-01","period_end":"2026-11-30"}`); got != http.StatusOK {
		t.Errorf("run: %d", got)
	}
	if got := do("POST", "/api/v1/admin/payouts/run", "admin", `{"period_start":"x"}`); got != http.StatusBadRequest && got != http.StatusUnprocessableEntity {
		t.Errorf("bad run: %d", got)
	}
	if got := do("POST", "/api/v1/admin/payouts/7/paid", "admin", `{"reference":"KBANK-1"}`); got != http.StatusOK {
		t.Errorf("paid: %d", got)
	}
}
