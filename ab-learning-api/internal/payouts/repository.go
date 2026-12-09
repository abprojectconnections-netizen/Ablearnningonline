package payouts

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"time"
)

type Store interface {
	// Run creates pending payouts for every instructor who earned money in
	// [start, end] and has no payout overlapping it. fee is in percent.
	Run(ctx context.Context, adminID int64, start, end time.Time, fee int) (RunResult, error)
	List(ctx context.Context, status string, limit int) ([]Payout, error)
	MarkPaid(ctx context.Context, adminID, id int64, reference string) (Payout, error)
}

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

// earningsSQL adds up what each instructor earned in [start, end):
//   - paid orders: each line gets its share of the coupon discount
//     (grand_total / subtotal) and of any partial refund
//     ((amount - refunded) / amount). Fully refunded orders have status
//     'refunded' and are left out;
//   - corporate seats charged to an organization's training budget.
const earningsSQL = `
SELECT instructor_id, user_id, SUM(amount) AS gross FROM (
  SELECT c.instructor_id, i.user_id,
         oi.price
         * (CASE WHEN o.subtotal > 0 THEN o.grand_total / o.subtotal ELSE 0 END)
         * (CASE WHEN p.amount > 0 THEN (p.amount - COALESCE(rf.refunded, 0)) / p.amount ELSE 0 END) AS amount
    FROM orders o
    JOIN payments p ON p.order_id = o.id AND p.status = 'success'
    JOIN order_items oi ON oi.order_id = o.id
    JOIN courses c ON c.id = oi.course_id
    JOIN instructors i ON i.id = c.instructor_id
    LEFT JOIN (SELECT payment_id, SUM(amount) AS refunded FROM refunds
                WHERE status = 'processed' GROUP BY payment_id) rf ON rf.payment_id = p.id
   WHERE o.status = 'paid' AND p.paid_at >= ? AND p.paid_at < ?
  UNION ALL
  SELECT c.instructor_id, i.user_id, cc.amount
    FROM corporate_enrollment_charges cc
    JOIN courses c ON c.id = cc.course_id
    JOIN instructors i ON i.id = c.instructor_id
   WHERE cc.created_at >= ? AND cc.created_at < ?
) earned
GROUP BY instructor_id, user_id
HAVING gross > 0`

func round2(v float64) float64 { return math.Round(v*100) / 100 }

func (r *Repository) Run(ctx context.Context, adminID int64, start, end time.Time, fee int) (RunResult, error) {
	res := RunResult{Created: []Payout{}, FeePercent: fee}
	conn, err := r.db.Conn(ctx)
	if err != nil {
		return res, err
	}
	defer conn.Close()
	// One run at a time across all API instances.
	var got sql.NullInt64
	if err := conn.QueryRowContext(ctx, `SELECT GET_LOCK('ablearning_payout_run', 5)`).Scan(&got); err != nil {
		return res, err
	}
	if got.Int64 != 1 {
		return res, ErrBusy
	}
	defer func() { _, _ = conn.ExecContext(context.Background(), `SELECT RELEASE_LOCK('ablearning_payout_run')`) }()

	tx, err := conn.BeginTx(ctx, nil)
	if err != nil {
		return res, err
	}
	defer func() { _ = tx.Rollback() }()

	// Refunds since earlier payouts were calculated become deductions first,
	// so this run can already take them off.
	clawed, err := recordClawbacks(ctx, tx)
	if err != nil {
		return res, fmt.Errorf("clawbacks: %w", err)
	}
	res.ClawbacksFound = clawed

	earnings, err := periodEarnings(ctx, tx, start, end)
	if err != nil {
		return res, fmt.Errorf("earnings: %w", err)
	}

	ds, de := start.Format(time.DateOnly), end.Format(time.DateOnly)
	for _, e := range earnings {
		var overlaps int
		if err := tx.QueryRowContext(ctx, `SELECT COUNT(*) FROM creator_payouts
			WHERE instructor_id = ? AND period_start <= ? AND period_end >= ?`, e.InstructorID, de, ds).Scan(&overlaps); err != nil {
			return res, err
		}
		if overlaps > 0 {
			res.Skipped++
			continue
		}
		gross := round2(e.Gross)
		feeAmt := round2(gross * float64(fee) / 100)
		p := Payout{InstructorID: e.InstructorID, PeriodStart: ds, PeriodEnd: de,
			Gross: gross, PlatformFee: feeAmt, Net: round2(gross - feeAmt), Status: "pending"}
		out, err := tx.ExecContext(ctx, `INSERT INTO creator_payouts
			(instructor_id, period_start, period_end, gross_amount, platform_fee, net_amount, from_run, status)
			VALUES (?, ?, ?, ?, ?, ?, 1, 'pending')`, p.InstructorID, ds, de, p.Gross, p.PlatformFee, p.Net)
		if err != nil {
			return res, fmt.Errorf("insert payout: %w", err)
		}
		p.ID, _ = out.LastInsertId()
		adj, err := applyClawbacks(ctx, tx, p.InstructorID, p.ID, p.Net)
		if err != nil {
			return res, fmt.Errorf("apply clawbacks: %w", err)
		}
		if adj > 0 {
			p.Adjustment = adj
			p.Net = round2(p.Net - adj)
			if _, err := tx.ExecContext(ctx, `UPDATE creator_payouts SET adjustment_amount = ?, net_amount = ? WHERE id = ?`,
				p.Adjustment, p.Net, p.ID); err != nil {
				return res, err
			}
		}
		body := fmt.Sprintf("รายได้สุทธิ %.2f บาท ช่วง %s ถึง %s รอการโอน", p.Net, ds, de)
		if adj > 0 {
			body += fmt.Sprintf(" (หักคืนจากการคืนเงินผู้เรียนหลังรอบก่อน %.2f บาท)", adj)
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO notifications (user_id, type, title, body) VALUES (?, 'payout_created', ?, ?)`,
			e.UserID, "สรุปรายได้รอบใหม่", body); err != nil {
			return res, err
		}
		res.Created = append(res.Created, p)
	}
	if err := audit(ctx, tx, adminID, "payout.run", 0, map[string]any{
		"period_start": ds, "period_end": de, "fee_percent": fee, "created": len(res.Created), "skipped": res.Skipped,
		"clawbacks_found": res.ClawbacksFound,
	}); err != nil {
		return res, err
	}
	return res, tx.Commit()
}

func audit(ctx context.Context, tx *sql.Tx, actor int64, action string, target int64, meta map[string]any) error {
	b, _ := json.Marshal(meta)
	var targetID any
	if target > 0 {
		targetID = target
	}
	_, err := tx.ExecContext(ctx, `INSERT INTO audit_logs (actor_id, action, target_type, target_id, metadata) VALUES (?, ?, 'payout', ?, ?)`,
		actor, action, targetID, string(b))
	return err
}

const payoutCols = `cp.id, cp.instructor_id,
	TRIM(CONCAT(COALESCE(pr.first_name, ''), ' ', COALESCE(pr.last_name, ''))), u.email,
	DATE_FORMAT(cp.period_start, '%Y-%m-%d'), DATE_FORMAT(cp.period_end, '%Y-%m-%d'),
	cp.gross_amount, cp.platform_fee, cp.net_amount, cp.adjustment_amount, cp.status, cp.paid_at, COALESCE(cp.reference, '')`

const payoutFrom = ` FROM creator_payouts cp
	JOIN instructors i ON i.id = cp.instructor_id
	JOIN users u ON u.id = i.user_id
	LEFT JOIN profiles pr ON pr.user_id = u.id`

func scanPayout(sc interface{ Scan(...any) error }) (Payout, error) {
	var p Payout
	var name, email string
	var paid sql.NullTime
	if err := sc.Scan(&p.ID, &p.InstructorID, &name, &email, &p.PeriodStart, &p.PeriodEnd,
		&p.Gross, &p.PlatformFee, &p.Net, &p.Adjustment, &p.Status, &paid, &p.Reference); err != nil {
		return p, err
	}
	p.InstructorName = name
	if name == "" {
		p.InstructorName = email
	}
	if paid.Valid {
		p.PaidAt = &paid.Time
	}
	return p, nil
}

func (r *Repository) List(ctx context.Context, status string, limit int) ([]Payout, error) {
	q := `SELECT ` + payoutCols + payoutFrom
	args := []any{}
	if status != "" {
		q += ` WHERE cp.status = ?`
		args = append(args, status)
	}
	q += ` ORDER BY cp.period_end DESC, cp.id DESC LIMIT ?`
	args = append(args, limit)
	rows, err := r.db.QueryContext(ctx, q, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Payout{}
	for rows.Next() {
		p, err := scanPayout(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

func (r *Repository) MarkPaid(ctx context.Context, adminID, id int64, reference string) (Payout, error) {
	tx, err := r.db.BeginTx(ctx, nil)
	if err != nil {
		return Payout{}, err
	}
	defer func() { _ = tx.Rollback() }()
	var status string
	var userID int64
	var net float64
	err = tx.QueryRowContext(ctx, `SELECT cp.status, i.user_id, cp.net_amount FROM creator_payouts cp
		JOIN instructors i ON i.id = cp.instructor_id WHERE cp.id = ? FOR UPDATE`, id).Scan(&status, &userID, &net)
	if errors.Is(err, sql.ErrNoRows) {
		return Payout{}, ErrNotFound
	}
	if err != nil {
		return Payout{}, err
	}
	if status != "pending" {
		return Payout{}, ErrState
	}
	if _, err := tx.ExecContext(ctx, `UPDATE creator_payouts SET status = 'paid', paid_at = NOW(), paid_by = ?, reference = ? WHERE id = ?`,
		adminID, reference, id); err != nil {
		return Payout{}, err
	}
	if _, err := tx.ExecContext(ctx, `INSERT INTO notifications (user_id, type, title, body) VALUES (?, 'payout_paid', ?, ?)`,
		userID, "โอนรายได้แล้ว", fmt.Sprintf("โอนรายได้ %.2f บาท อ้างอิง %s", net, reference)); err != nil {
		return Payout{}, err
	}
	if err := audit(ctx, tx, adminID, "payout.paid", id, map[string]any{"reference": reference, "net_amount": net}); err != nil {
		return Payout{}, err
	}
	p, err := scanPayout(tx.QueryRowContext(ctx, `SELECT `+payoutCols+payoutFrom+` WHERE cp.id = ?`, id))
	if err != nil {
		return Payout{}, err
	}
	return p, tx.Commit()
}
