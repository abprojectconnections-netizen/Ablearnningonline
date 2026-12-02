package admin

import (
	"context"
	"errors"
	"fmt"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/ablearning/api/internal/database"
	"github.com/ablearning/api/internal/payments"
)

// fakeGateway stands in for Stripe: it records calls and can refuse.
type fakeGateway struct {
	mu     sync.Mutex
	keys   []string
	refuse bool
}

func (g *fakeGateway) RefundAtGateway(_ context.Context, provider, _ string, _ float64, key string) (string, error) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.keys = append(g.keys, provider+":"+key)
	if g.refuse {
		return "", errors.New("card_declined")
	}
	return "re_" + key, nil
}

// TestAdminRefundAgainstMySQL: partial and full refunds go through the
// gateway, a refusal is recorded as rejected without counting money, and
// concurrent requests cannot refund more than was paid.
func TestAdminRefundAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL refund test")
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
	var adminID, courseID int64
	if err := db.QueryRow(`SELECT id FROM users WHERE email = 'admin@ablearning.co'`).Scan(&adminID); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(`SELECT id FROM courses WHERE status = 'published' AND COALESCE(discount_price, price) > 0 ORDER BY id LIMIT 1`).Scan(&courseID); err != nil {
		t.Fatal(err)
	}

	// A paid sandbox order for a brand-new learner.
	ctx := context.Background()
	email := fmt.Sprintf("refund-test-%d@example.test", time.Now().UnixNano())
	res, err := db.Exec(`INSERT INTO users (role_id, email, password_hash, status) SELECT id, ?, 'x', 'active' FROM roles WHERE code = 'learner'`, email)
	if err != nil {
		t.Fatal(err)
	}
	learner, _ := res.LastInsertId()
	pay := payments.NewService(payments.NewRepository(db), payments.NewSandboxProvider("refund-test-secret"))
	order, err := pay.Checkout(ctx, learner, fmt.Sprintf("refund-test-%d", learner), payments.CheckoutRequest{CourseIDs: []int64{courseID}, Method: "card"})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pay.SandboxComplete(ctx, learner, order.Code, true); err != nil {
		t.Fatal(err)
	}
	var paymentID int64
	var amount float64
	if err := db.QueryRow(`SELECT p.id, p.amount FROM payments p JOIN orders o ON o.id = p.order_id WHERE o.order_code = ?`, order.Code).Scan(&paymentID, &amount); err != nil {
		t.Fatal(err)
	}

	gw := &fakeGateway{}
	svc := NewService(NewRepository(db), gw)
	part := amount / 4

	// 1. A refused refund is kept as rejected and moves nothing.
	gw.refuse = true
	if _, err := svc.Refund(paymentID, adminID, RefundRequest{Amount: &part, Reason: "customer asked"}); !errors.Is(err, ErrGateway) {
		t.Fatalf("refused: %v", err)
	}
	var rejected int
	_ = db.QueryRow(`SELECT COUNT(*) FROM refunds WHERE payment_id = ? AND status = 'rejected' AND failure_reason LIKE '%card_declined%'`, paymentID).Scan(&rejected)
	if rejected != 1 {
		t.Fatalf("rejected rows = %d", rejected)
	}

	// 2. A partial refund goes through the gateway with a per-refund key.
	gw.refuse = false
	r1, err := svc.Refund(paymentID, adminID, RefundRequest{Amount: &part, Reason: "customer asked"})
	if err != nil || r1.OrderStatus != "paid" || r1.ProviderRef == "" || r1.TotalRefunded < part-1e-6 || r1.TotalRefunded > part+1e-6 {
		t.Fatalf("partial: %+v %v", r1, err)
	}
	if last := gw.keys[len(gw.keys)-1]; last != fmt.Sprintf("sandbox:refund-%d", r1.RefundID) {
		t.Fatalf("gateway key = %s", last)
	}

	// 3. Concurrent "refund the rest" requests: exactly one succeeds.
	var wg sync.WaitGroup
	var ok, conflict int
	var mu sync.Mutex
	for i := 0; i < 4; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, err := svc.Refund(paymentID, adminID, RefundRequest{Reason: "close the order"})
			mu.Lock()
			defer mu.Unlock()
			if err == nil {
				ok++
			} else if errors.Is(err, ErrState) {
				conflict++
			} else {
				t.Errorf("concurrent refund: %v", err)
			}
		}()
	}
	wg.Wait()
	if ok != 1 || conflict != 3 {
		t.Fatalf("concurrent: ok=%d conflict=%d", ok, conflict)
	}

	var processed float64
	var status string
	_ = db.QueryRow(`SELECT COALESCE(SUM(amount),0) FROM refunds WHERE payment_id = ? AND status = 'processed'`, paymentID).Scan(&processed)
	_ = db.QueryRow(`SELECT status FROM orders WHERE order_code = ?`, order.Code).Scan(&status)
	if processed < amount-1e-6 || processed > amount+1e-6 || status != "refunded" {
		t.Fatalf("after full refund: processed=%v of %v, order %s", processed, amount, status)
	}
	var audits int
	_ = db.QueryRow(`SELECT COUNT(*) FROM audit_logs WHERE target_type = 'payment' AND target_id = ? AND action IN ('payment.refund','payment.refund_failed')`, paymentID).Scan(&audits)
	if audits != 3 {
		t.Fatalf("audit rows = %d, want 3 (1 failed + 2 processed)", audits)
	}
}
