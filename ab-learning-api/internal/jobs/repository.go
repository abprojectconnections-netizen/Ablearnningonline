package jobs

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
)

type Store interface {
	List(ctx context.Context, viewerID int64, query string) ([]Job, error)
	Get(ctx context.Context, viewerID, id int64) (Job, error)
	MyApplications(ctx context.Context, userID int64) ([]Job, error)
	// PortfolioTags returns the user's portfolio id and every project tag;
	// projects counts the projects (0 means nothing to show an employer).
	PortfolioTags(ctx context.Context, userID int64) (portfolioID int64, projects int, tags []string, err error)
	JobOwner(ctx context.Context, jobID int64) (int64, error)
	// Apply inserts the application and the employer's notification in one
	// transaction; ErrAlreadyIn when the learner applied before.
	Apply(ctx context.Context, userID, jobID, portfolioID int64, score *float64, jobTitle string) error
}

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

const jobSelect = `SELECT j.id, j.title, e.company_name, COALESCE(j.description, ''), COALESCE(j.requirements, ''),
	COALESCE(j.skill_tags, JSON_ARRAY()), COALESCE(j.location, ''), COALESCE(j.is_remote, 0) = 1,
	j.salary_min, j.salary_max, COALESCE(j.employment_type, 'full_time'), COALESCE(j.status, 'open'), j.created_at,
	ja.status, ja.match_score, ja.applied_at
	FROM jobs j
	JOIN employers e ON e.id = j.employer_id
	LEFT JOIN job_applications ja ON ja.job_id = j.id AND ja.user_id = ?`

func scanJob(s interface{ Scan(...any) error }) (Job, error) {
	var j Job
	var tags []byte
	var smin, smax, score sql.NullFloat64
	var appStatus sql.NullString
	var appliedAt sql.NullTime
	err := s.Scan(&j.ID, &j.Title, &j.Company, &j.Description, &j.Requirements, &tags, &j.Location, &j.Remote,
		&smin, &smax, &j.EmploymentType, &j.Status, &j.CreatedAt, &appStatus, &score, &appliedAt)
	if err != nil {
		return j, err
	}
	if json.Unmarshal(tags, &j.SkillTags) != nil || j.SkillTags == nil {
		j.SkillTags = []string{}
	}
	if smin.Valid {
		j.SalaryMin = &smin.Float64
	}
	if smax.Valid {
		j.SalaryMax = &smax.Float64
	}
	if appStatus.Valid {
		j.Applied, j.AppliedStatus = true, appStatus.String
	}
	if score.Valid {
		j.MatchScore = &score.Float64
	}
	if appliedAt.Valid {
		j.AppliedAt = &appliedAt.Time
	}
	return j, nil
}

func (r *Repository) query(ctx context.Context, q string, args ...any) ([]Job, error) {
	rows, err := r.db.QueryContext(ctx, q, args...)
	if err != nil {
		return nil, fmt.Errorf("list jobs: %w", err)
	}
	defer rows.Close()
	var out []Job
	for rows.Next() {
		j, err := scanJob(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, j)
	}
	return out, rows.Err()
}

// escapeLike makes user text match literally inside LIKE.
func escapeLike(s string) string {
	return strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(s)
}

func (r *Repository) List(ctx context.Context, viewerID int64, query string) ([]Job, error) {
	q := jobSelect + ` WHERE j.status = 'open'`
	args := []any{viewerID}
	if query != "" {
		like := "%" + escapeLike(query) + "%"
		q += ` AND (j.title LIKE ? OR e.company_name LIKE ? OR CAST(j.skill_tags AS CHAR) LIKE ?)`
		args = append(args, like, like, like)
	}
	return r.query(ctx, q+` ORDER BY j.created_at DESC, j.id DESC LIMIT 50`, args...)
}

func (r *Repository) Get(ctx context.Context, viewerID, id int64) (Job, error) {
	j, err := scanJob(r.db.QueryRowContext(ctx, jobSelect+` WHERE j.id = ?`, viewerID, id))
	if errors.Is(err, sql.ErrNoRows) {
		return Job{}, ErrNotFound
	}
	return j, err
}

func (r *Repository) MyApplications(ctx context.Context, userID int64) ([]Job, error) {
	return r.query(ctx, jobSelect+` WHERE ja.id IS NOT NULL ORDER BY ja.applied_at DESC, ja.id DESC LIMIT 100`, userID)
}

func (r *Repository) PortfolioTags(ctx context.Context, userID int64) (int64, int, []string, error) {
	var pid int64
	err := r.db.QueryRowContext(ctx, `SELECT id FROM portfolios WHERE user_id = ?`, userID).Scan(&pid)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, 0, nil, nil
	}
	if err != nil {
		return 0, 0, nil, err
	}
	rows, err := r.db.QueryContext(ctx, `SELECT COALESCE(skill_tags, JSON_ARRAY()) FROM portfolio_projects WHERE portfolio_id = ?`, pid)
	if err != nil {
		return 0, 0, nil, err
	}
	defer rows.Close()
	var tags []string
	n := 0
	for rows.Next() {
		var raw []byte
		if err := rows.Scan(&raw); err != nil {
			return 0, 0, nil, err
		}
		n++
		var t []string
		if json.Unmarshal(raw, &t) == nil {
			tags = append(tags, t...)
		}
	}
	return pid, n, tags, rows.Err()
}

func (r *Repository) JobOwner(ctx context.Context, jobID int64) (int64, error) {
	var uid int64
	err := r.db.QueryRowContext(ctx, `SELECT e.user_id FROM jobs j JOIN employers e ON e.id = j.employer_id WHERE j.id = ?`, jobID).Scan(&uid)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, ErrNotFound
	}
	return uid, err
}

func (r *Repository) Apply(ctx context.Context, userID, jobID, portfolioID int64, score *float64, jobTitle string) error {
	tx, err := r.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	res, err := tx.ExecContext(ctx, `INSERT IGNORE INTO job_applications (job_id, user_id, portfolio_id, match_score, status, applied_at)
		VALUES (?, ?, ?, ?, 'submitted', ?)`, jobID, userID, portfolioID, score, time.Now().UTC())
	if err != nil {
		return fmt.Errorf("apply: %w", err)
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return ErrAlreadyIn
	}
	if _, err := tx.ExecContext(ctx, `INSERT INTO notifications (user_id, type, title, body)
		SELECT e.user_id, 'job_application', 'มีผู้สมัครงานใหม่', ?
		FROM jobs j JOIN employers e ON e.id = j.employer_id WHERE j.id = ?`,
		"มีผู้สมัครตำแหน่ง "+jobTitle, jobID); err != nil {
		return fmt.Errorf("notify employer: %w", err)
	}
	return tx.Commit()
}
