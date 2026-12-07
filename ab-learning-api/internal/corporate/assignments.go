package corporate

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"strings"
)

// Assign enrolls employees in every course of a learning path, in one
// transaction. The organization row is locked so concurrent assignments
// cannot overspend the budget. Courses an employee is already enrolled in
// (bought personally or assigned before) cost nothing.
func (r *Repository) Assign(ctx context.Context, orgID, actorID, pathID int64, orgUserIDs []int64) (AssignResult, error) {
	var res AssignResult
	tx, err := r.db.BeginTx(ctx, nil)
	if err != nil {
		return res, err
	}
	defer func() { _ = tx.Rollback() }()

	var budget float64
	if err := tx.QueryRowContext(ctx, `SELECT training_budget FROM organizations WHERE id = ? FOR UPDATE`, orgID).Scan(&budget); err != nil {
		return res, err
	}
	var pathName string
	err = tx.QueryRowContext(ctx, `SELECT name FROM learning_paths WHERE id = ? AND organization_id = ?`, pathID, orgID).Scan(&pathName)
	if errors.Is(err, sql.ErrNoRows) {
		return res, ErrNotFound
	}
	if err != nil {
		return res, err
	}

	type course struct {
		id    int64
		price float64
	}
	var courses []course
	rows, err := tx.QueryContext(ctx, `SELECT c.id, COALESCE(c.discount_price, c.price) FROM learning_path_courses lpc
		JOIN courses c ON c.id = lpc.course_id WHERE lpc.learning_path_id = ? AND c.status = 'published'`, pathID)
	if err != nil {
		return res, err
	}
	for rows.Next() {
		var c course
		if err := rows.Scan(&c.id, &c.price); err != nil {
			_ = rows.Close()
			return res, err
		}
		courses = append(courses, c)
	}
	_ = rows.Close()
	if len(courses) == 0 {
		return res, ValidationError{"this learning path has no published courses"}
	}

	type seat struct {
		user, course int64
		price        float64
	}
	type member struct{ orgUser, user int64 }
	var members []member
	var seats []seat
	for _, ou := range orgUserIDs {
		var m member
		m.orgUser = ou
		err := tx.QueryRowContext(ctx, `SELECT user_id FROM organization_users WHERE id = ? AND organization_id = ? AND status = 'active'`,
			ou, orgID).Scan(&m.user)
		if errors.Is(err, sql.ErrNoRows) {
			return res, fmt.Errorf("%w: employee %d", ErrNotFound, ou)
		}
		if err != nil {
			return res, err
		}
		var assigned int
		if err := tx.QueryRowContext(ctx, `SELECT COUNT(*) FROM learning_path_assignments WHERE learning_path_id = ? AND organization_user_id = ?`,
			pathID, ou).Scan(&assigned); err != nil {
			return res, err
		}
		if assigned > 0 {
			res.AlreadyAssigned++
			continue
		}
		members = append(members, m)
		for _, c := range courses {
			var enrolled int
			if err := tx.QueryRowContext(ctx, `SELECT COUNT(*) FROM enrollments WHERE user_id = ? AND course_id = ?`, m.user, c.id).Scan(&enrolled); err != nil {
				return res, err
			}
			if enrolled == 0 {
				seats = append(seats, seat{m.user, c.id, c.price})
				res.Charged += c.price
			}
		}
	}
	res.Charged = math.Round(res.Charged*100) / 100
	if res.Charged > budget+1e-9 {
		return AssignResult{}, BudgetError{Needed: res.Charged, Available: budget}
	}

	for _, s := range seats {
		if _, err := tx.ExecContext(ctx, `INSERT INTO enrollments (user_id, course_id) VALUES (?, ?)`, s.user, s.course); err != nil {
			return AssignResult{}, fmt.Errorf("enroll: %w", err)
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO corporate_enrollment_charges
			(organization_id, learning_path_id, user_id, course_id, amount, created_by) VALUES (?, ?, ?, ?, ?, ?)`,
			orgID, pathID, s.user, s.course, s.price, actorID); err != nil {
			return AssignResult{}, fmt.Errorf("charge: %w", err)
		}
	}
	for _, m := range members {
		if _, err := tx.ExecContext(ctx, `INSERT INTO learning_path_assignments (learning_path_id, organization_user_id) VALUES (?, ?)`,
			pathID, m.orgUser); err != nil {
			return AssignResult{}, err
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO notifications (user_id, type, title, body) VALUES (?, 'learning_path_assigned', ?, ?)`,
			m.user, "ได้รับมอบหมายเส้นทางการเรียนรู้", "องค์กรของคุณมอบหมาย \""+pathName+"\" เริ่มเรียนได้ที่ My Learning"); err != nil {
			return AssignResult{}, err
		}
	}
	if _, err := tx.ExecContext(ctx, `UPDATE organizations SET training_budget = training_budget - ? WHERE id = ?`, res.Charged, orgID); err != nil {
		return AssignResult{}, err
	}
	meta, _ := json.Marshal(map[string]any{"organization_id": orgID, "employees": len(members),
		"new_enrollments": len(seats), "charged": res.Charged})
	if _, err := tx.ExecContext(ctx, `INSERT INTO audit_logs (actor_id, action, target_type, target_id, metadata) VALUES (?, 'corporate.assign', 'learning_path', ?, ?)`,
		actorID, pathID, string(meta)); err != nil {
		return AssignResult{}, err
	}
	res.Assigned = len(members)
	res.NewEnrollments = len(seats)
	res.BudgetLeft = math.Round((budget-res.Charged)*100) / 100
	return res, tx.Commit()
}

// Assignments lists a path's employees with live progress from enrollments.
func (r *Repository) Assignments(ctx context.Context, orgID, pathID int64) ([]Assignment, error) {
	var x int
	err := r.db.QueryRowContext(ctx, `SELECT 1 FROM learning_paths WHERE id = ? AND organization_id = ?`, pathID, orgID).Scan(&x)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	rows, err := r.db.QueryContext(ctx, `
		SELECT ou.id, TRIM(CONCAT(COALESCE(p.first_name,''), ' ', COALESCE(p.last_name,''))), u.email,
		       COALESCE(ou.department, ''), a.assigned_at,
		       COALESCE(SUM(COALESCE(e.progress_pct, 0)) / NULLIF(COUNT(lpc.id), 0), 0),
		       COALESCE(SUM(e.status = 'completed'), 0), COUNT(lpc.id)
		  FROM learning_path_assignments a
		  JOIN organization_users ou ON ou.id = a.organization_user_id
		  JOIN users u ON u.id = ou.user_id
		  LEFT JOIN profiles p ON p.user_id = u.id
		  JOIN learning_path_courses lpc ON lpc.learning_path_id = a.learning_path_id
		  LEFT JOIN enrollments e ON e.user_id = u.id AND e.course_id = lpc.course_id
		 WHERE a.learning_path_id = ?
		 GROUP BY ou.id, p.first_name, p.last_name, u.email, ou.department, a.assigned_at
		 ORDER BY a.assigned_at, ou.id`, pathID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []Assignment{}
	for rows.Next() {
		var a Assignment
		if err := rows.Scan(&a.OrgUserID, &a.Name, &a.Email, &a.Department, &a.AssignedAt,
			&a.ProgressPct, &a.CoursesCompleted, &a.CoursesTotal); err != nil {
			return nil, err
		}
		a.ProgressPct = math.Round(a.ProgressPct*10) / 10
		if strings.TrimSpace(a.Name) == "" {
			a.Name = a.Email
		}
		out = append(out, a)
	}
	return out, rows.Err()
}

// Unassign removes the assignment. Enrollments and charges stay: the seats
// were paid for and the employee keeps access.
func (r *Repository) Unassign(ctx context.Context, orgID, actorID, pathID, orgUserID int64) error {
	tx, err := r.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	res, err := tx.ExecContext(ctx, `DELETE a FROM learning_path_assignments a
		JOIN learning_paths lp ON lp.id = a.learning_path_id
		WHERE a.learning_path_id = ? AND a.organization_user_id = ? AND lp.organization_id = ?`, pathID, orgUserID, orgID)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return ErrNotFound
	}
	meta, _ := json.Marshal(map[string]any{"organization_id": orgID, "organization_user_id": orgUserID})
	if _, err := tx.ExecContext(ctx, `INSERT INTO audit_logs (actor_id, action, target_type, target_id, metadata) VALUES (?, 'corporate.unassign', 'learning_path', ?, ?)`,
		actorID, pathID, string(meta)); err != nil {
		return err
	}
	return tx.Commit()
}

// MyPaths lists learning paths assigned to a learner, with their progress.
func (r *Repository) MyPaths(ctx context.Context, userID int64) ([]MyPath, error) {
	rows, err := r.db.QueryContext(ctx, `
		SELECT lp.id, lp.name, COALESCE(lp.goal, ''), DATE_FORMAT(lp.deadline, '%Y-%m-%d'), o.name
		  FROM learning_path_assignments a
		  JOIN organization_users ou ON ou.id = a.organization_user_id AND ou.status = 'active'
		  JOIN learning_paths lp ON lp.id = a.learning_path_id
		  JOIN organizations o ON o.id = lp.organization_id
		 WHERE ou.user_id = ?
		 ORDER BY lp.deadline IS NULL, lp.deadline, lp.id`, userID)
	if err != nil {
		return nil, err
	}
	out := []MyPath{}
	for rows.Next() {
		var p MyPath
		var dl sql.NullString
		if err := rows.Scan(&p.ID, &p.Name, &p.Goal, &dl, &p.Organization); err != nil {
			_ = rows.Close()
			return nil, err
		}
		if dl.Valid {
			p.Deadline = &dl.String
		}
		p.Courses = []MyPathCourse{}
		out = append(out, p)
	}
	_ = rows.Close()
	if err := rows.Err(); err != nil {
		return nil, err
	}
	for i := range out {
		cr, err := r.db.QueryContext(ctx, `SELECT c.id, c.title, COALESCE(e.progress_pct, 0), COALESCE(e.status = 'completed', FALSE)
			FROM learning_path_courses lpc JOIN courses c ON c.id = lpc.course_id
			LEFT JOIN enrollments e ON e.course_id = c.id AND e.user_id = ?
			WHERE lpc.learning_path_id = ? ORDER BY lpc.id`, userID, out[i].ID)
		if err != nil {
			return nil, err
		}
		var sum float64
		for cr.Next() {
			var c MyPathCourse
			if err := cr.Scan(&c.ID, &c.Title, &c.ProgressPct, &c.Completed); err != nil {
				_ = cr.Close()
				return nil, err
			}
			sum += c.ProgressPct
			out[i].Courses = append(out[i].Courses, c)
		}
		_ = cr.Close()
		if n := len(out[i].Courses); n > 0 {
			out[i].ProgressPct = math.Round(sum/float64(n)*10) / 10
		}
	}
	return out, nil
}
