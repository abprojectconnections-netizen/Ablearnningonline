package payouts

import (
	"context"
	"database/sql"
	"time"
)

// Clawback: a payout's gross is a snapshot of the period's earnings when the
// run happened. A refund processed later lowers those earnings, so the
// instructor was paid too much. Each run recomputes the earnings of every
// earlier run-made payout; any new shortfall becomes a payout_adjustments
// row (the instructor's net share, using that payout's fee ratio), and is
// deducted from the instructor's next payouts, never below zero. What does
// not fit stays pending for a later run.

const epsilon = 0.005

// periodEarnings returns each instructor's gross for [start, end] (whole days).
func periodEarnings(ctx context.Context, tx *sql.Tx, start, end time.Time) ([]Earning, error) {
	next := end.AddDate(0, 0, 1)
	rows, err := tx.QueryContext(ctx, earningsSQL, start, next, start, next)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Earning
	for rows.Next() {
		var e Earning
		if err := rows.Scan(&e.InstructorID, &e.UserID, &e.Gross); err != nil {
			return nil, err
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

type sourcePayout struct {
	id, instructorID int64
	start, end       time.Time
	gross, fee       float64
	claimed          float64 // gross already turned into adjustments
}

// recordClawbacks inserts adjustments for new shortfalls on earlier
// run-made payouts and returns how many it found.
func recordClawbacks(ctx context.Context, tx *sql.Tx) (int, error) {
	rows, err := tx.QueryContext(ctx, `SELECT cp.id, cp.instructor_id, cp.period_start, cp.period_end,
			cp.gross_amount, cp.platform_fee,
			COALESCE((SELECT SUM(a.gross_amount) FROM payout_adjustments a WHERE a.source_payout_id = cp.id), 0)
		FROM creator_payouts cp WHERE cp.from_run = 1 AND cp.gross_amount > 0
		ORDER BY cp.period_start, cp.id FOR UPDATE`)
	if err != nil {
		return 0, err
	}
	var sources []sourcePayout
	for rows.Next() {
		var sp sourcePayout
		if err := rows.Scan(&sp.id, &sp.instructorID, &sp.start, &sp.end, &sp.gross, &sp.fee, &sp.claimed); err != nil {
			_ = rows.Close()
			return 0, err
		}
		sources = append(sources, sp)
	}
	_ = rows.Close()
	if err := rows.Err(); err != nil {
		return 0, err
	}

	// One earnings query per distinct period.
	type period struct{ s, e string }
	now := map[period]map[int64]float64{}
	found := 0
	for _, sp := range sources {
		key := period{sp.start.Format(time.DateOnly), sp.end.Format(time.DateOnly)}
		byInstr, ok := now[key]
		if !ok {
			es, err := periodEarnings(ctx, tx, sp.start, sp.end)
			if err != nil {
				return 0, err
			}
			byInstr = map[int64]float64{}
			for _, e := range es {
				byInstr[e.InstructorID] = e.Gross
			}
			now[key] = byInstr
		}
		short := round2(sp.gross - round2(byInstr[sp.instructorID]) - sp.claimed)
		if short < epsilon {
			continue
		}
		amount := round2(short * (1 - sp.fee/sp.gross))
		if _, err := tx.ExecContext(ctx, `INSERT INTO payout_adjustments
			(instructor_id, source_payout_id, gross_amount, amount) VALUES (?, ?, ?, ?)`,
			sp.instructorID, sp.id, short, amount); err != nil {
			return 0, err
		}
		found++
	}
	return found, nil
}

// applyClawbacks deducts pending adjustments of the instructor from a new
// payout worth `available` (net), oldest first, and returns the total
// deducted. An adjustment larger than what is left is split: the part
// deducted is recorded against this payout, the rest stays pending.
func applyClawbacks(ctx context.Context, tx *sql.Tx, instructorID, payoutID int64, available float64) (float64, error) {
	rows, err := tx.QueryContext(ctx, `SELECT id, source_payout_id, gross_amount, amount FROM payout_adjustments
		WHERE instructor_id = ? AND applied_payout_id IS NULL ORDER BY id FOR UPDATE`, instructorID)
	if err != nil {
		return 0, err
	}
	type pending struct {
		id, source    int64
		gross, amount float64
	}
	var list []pending
	for rows.Next() {
		var a pending
		if err := rows.Scan(&a.id, &a.source, &a.gross, &a.amount); err != nil {
			_ = rows.Close()
			return 0, err
		}
		list = append(list, a)
	}
	_ = rows.Close()
	if err := rows.Err(); err != nil {
		return 0, err
	}

	left := round2(available)
	total := 0.0
	for _, a := range list {
		if left < epsilon {
			break
		}
		if a.amount <= left+epsilon {
			if _, err := tx.ExecContext(ctx, `UPDATE payout_adjustments SET applied_payout_id = ? WHERE id = ?`, payoutID, a.id); err != nil {
				return 0, err
			}
			left = round2(left - a.amount)
			total = round2(total + a.amount)
			continue
		}
		// Split: deduct `left` now, keep the rest pending. Gross is split in
		// the same proportion so the source's claimed total stays exact.
		part := left
		partGross := round2(a.gross * part / a.amount)
		if _, err := tx.ExecContext(ctx, `UPDATE payout_adjustments SET amount = ?, gross_amount = ? WHERE id = ?`,
			round2(a.amount-part), round2(a.gross-partGross), a.id); err != nil {
			return 0, err
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO payout_adjustments
			(instructor_id, source_payout_id, applied_payout_id, gross_amount, amount) VALUES (?, ?, ?, ?, ?)`,
			instructorID, a.source, payoutID, partGross, part); err != nil {
			return 0, err
		}
		total = round2(total + part)
		left = 0
	}
	return total, nil
}
