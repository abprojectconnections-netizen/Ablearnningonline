package payouts

import (
	"context"
	"errors"
	"fmt"
	"math"
	"os"
	"testing"
	"time"

	"github.com/ablearning/api/internal/database"
)

// TestPayoutsAgainstMySQL: earnings follow coupons and partial refunds,
// refunded and unpaid orders are left out, re-running skips overlaps, and
// marking paid notifies the instructor and is audited.
func TestPayoutsAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL payouts test")
	}
	if err := database.Migrate(dsn, "../../db/migrations"); err != nil {
		t.Fatalf("migrate: %v", err)
	}
	db, err := database.Open(dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.SeedDev(db); err != nil {
		t.Fatalf("seed: %v", err)
	}
	exec := func(q string, args ...any) int64 {
		t.Helper()
		res, err := db.Exec(q, args...)
		if err != nil {
			t.Fatalf("%s: %v", q, err)
		}
		id, _ := res.LastInsertId()
		return id
	}
	var admin, category int64
	if err := db.QueryRow(`SELECT id FROM users WHERE email = 'admin@ablearning.co'`).Scan(&admin); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(`SELECT id FROM categories ORDER BY id LIMIT 1`).Scan(&category); err != nil {
		t.Fatal(err)
	}

	// A fresh instructor, course and learner, so other data cannot interfere.
	stamp := time.Now().UnixNano()
	instrUser := exec(`INSERT INTO users (role_id, email, password_hash, status) SELECT id, ?, 'x', 'active' FROM roles WHERE code = 'instructor'`,
		fmt.Sprintf("payout-instr-%d@example.test", stamp))
	instr := exec(`INSERT INTO instructors (user_id) VALUES (?)`, instrUser)
	course := exec(`INSERT INTO courses (instructor_id, category_id, title, slug, price, status) VALUES (?, ?, 'Payout course', ?, 1000, 'published')`,
		instr, category, fmt.Sprintf("payout-course-%d", stamp))
	learner := exec(`INSERT INTO users (role_id, email, password_hash, status) SELECT id, ?, 'x', 'active' FROM roles WHERE code = 'learner'`,
		fmt.Sprintf("payout-learner-%d@example.test", stamp))

	order := func(code, status string, subtotal, grand float64, payment string, paidAt string) int64 {
		o := exec(`INSERT INTO orders (order_code, user_id, subtotal, discount_total, grand_total, status) VALUES (?, ?, ?, ?, ?, ?)`,
			fmt.Sprintf("%s-%d", code, stamp%1e9), learner, subtotal, subtotal-grand, grand, status)
		exec(`INSERT INTO order_items (order_id, course_id, price) VALUES (?, ?, ?)`, o, course, subtotal)
		return exec(`INSERT INTO payments (order_id, method, provider, amount, status, paid_at) VALUES (?, 'card', 'sandbox', ?, ?, ?)`,
			o, grand, payment, paidAt)
	}
	// 1000 with a 200 coupon, then 200 refunded: earns 1000 * 0.8 * 0.75 = 600.
	// With the 400 corporate seat below: 1000 gross, 200 fee, 800 net.
	paid := order("PO-A", "paid", 1000, 800, "success", "2020-01-15 10:00:00")
	exec(`INSERT INTO refunds (payment_id, amount, reason, status) VALUES (?, 200, 'partial', 'processed')`, paid)
	exec(`INSERT INTO refunds (payment_id, amount, reason, status) VALUES (?, 300, 'declined', 'rejected')`, paid)
	order("PO-B", "refunded", 1000, 1000, "success", "2020-01-16 10:00:00") // fully refunded
	order("PO-C", "pending", 1000, 1000, "pending", "2020-01-17 10:00:00")  // never paid
	order("PO-D", "paid", 1000, 1000, "success", "2020-02-01 00:00:00")     // after the period
	// A corporate seat charged to an organization's budget adds 400.
	org := exec(`INSERT INTO organizations (name, training_budget) VALUES (?, 0)`, fmt.Sprintf("Payout Org %d", stamp))
	exec(`INSERT INTO corporate_enrollment_charges (organization_id, user_id, course_id, amount, created_at) VALUES (?, ?, ?, 400, '2020-01-20 09:00:00')`,
		org, learner, course)

	svc := NewService(NewRepository(db), func(context.Context) int { return 20 })
	ctx := context.Background()
	res, err := svc.Run(ctx, admin, RunRequest{PeriodStart: "2020-01-01", PeriodEnd: "2020-01-31"})
	if err != nil {
		t.Fatal(err)
	}
	var mine *Payout
	for i := range res.Created {
		if res.Created[i].InstructorID == instr {
			mine = &res.Created[i]
		}
	}
	if mine == nil {
		t.Fatalf("no payout for the test instructor: %+v", res)
	}
	near := func(a, b float64) bool { return math.Abs(a-b) < 0.005 }
	if !near(mine.Gross, 1000) || !near(mine.PlatformFee, 200) || !near(mine.Net, 800) || mine.Status != "pending" {
		t.Fatalf("payout = %+v", mine)
	}

	// Running again, or with an overlapping period, creates nothing for us.
	again, err := svc.Run(ctx, admin, RunRequest{PeriodStart: "2020-01-20", PeriodEnd: "2020-02-10"})
	if err != nil {
		t.Fatal(err)
	}
	for _, p := range again.Created {
		if p.InstructorID == instr {
			t.Fatalf("overlapping period created a second payout: %+v", p)
		}
	}
	if again.Skipped == 0 {
		t.Fatal("expected the instructor to be skipped")
	}

	if _, err := svc.MarkPaid(ctx, admin, mine.ID, MarkPaidRequest{Reference: "x"}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("short reference: %v", err)
	}
	p, err := svc.MarkPaid(ctx, admin, mine.ID, MarkPaidRequest{Reference: "KBANK-0001"})
	if err != nil || p.Status != "paid" || p.PaidAt == nil || p.Reference != "KBANK-0001" {
		t.Fatalf("mark paid: %+v %v", p, err)
	}
	if _, err := svc.MarkPaid(ctx, admin, mine.ID, MarkPaidRequest{Reference: "KBANK-0002"}); !errors.Is(err, ErrState) {
		t.Fatalf("paying twice: %v", err)
	}

	var notes, audits int
	_ = db.QueryRow(`SELECT COUNT(*) FROM notifications WHERE user_id = ? AND type IN ('payout_created','payout_paid')`, instrUser).Scan(&notes)
	_ = db.QueryRow(`SELECT COUNT(*) FROM audit_logs WHERE action = 'payout.paid' AND target_id = ?`, mine.ID).Scan(&audits)
	if notes != 2 || audits != 1 {
		t.Fatalf("notifications=%d audits=%d", notes, audits)
	}
	list, err := svc.List(ctx, "paid", 200)
	if err != nil {
		t.Fatal(err)
	}
	found := false
	for _, item := range list {
		found = found || item.ID == mine.ID
	}
	if !found {
		t.Fatal("paid payout missing from the list")
	}
}
