package talent

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
)

type Store interface {
	EmployerID(ctx context.Context, userID int64) (int64, error)
	Search(ctx context.Context, employerID int64, q Query) ([]Candidate, error)
	IsOpenToWork(ctx context.Context, userID int64) (bool, error)
	SetShortlisted(ctx context.Context, employerID, userID int64, on bool) error
}

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

func (r *Repository) EmployerID(ctx context.Context, userID int64) (int64, error) {
	var id int64
	err := r.db.QueryRowContext(ctx, `SELECT id FROM employers WHERE user_id = ?`, userID).Scan(&id)
	if errors.Is(err, sql.ErrNoRows) {
		return 0, ErrNotEmployer
	}
	return id, err
}

var likeEscaper = strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`)

// Search returns open-to-work learners, newest portfolio activity first.
// It reads Limit+1 rows so the service can tell whether a next page exists.
func (r *Repository) Search(ctx context.Context, employerID int64, q Query) ([]Candidate, error) {
	where := []string{"pf.open_to_work = TRUE", "u.status = 'active'", "ro.code = 'learner'"}
	args := []any{employerID}
	if q.Text != "" {
		like := "%" + likeEscaper.Replace(q.Text) + "%"
		where = append(where, `(pf.headline LIKE ? OR pf.summary LIKE ? OR p.first_name LIKE ?
			OR EXISTS (SELECT 1 FROM portfolio_projects pp WHERE pp.portfolio_id = pf.id AND pp.title LIKE ?))`)
		args = append(args, like, like, like, like)
	}
	if q.Skill != "" {
		where = append(where, `EXISTS (SELECT 1 FROM portfolio_projects pp WHERE pp.portfolio_id = pf.id
			AND JSON_SEARCH(LOWER(pp.skill_tags), 'one', LOWER(?)) IS NOT NULL)`)
		args = append(args, q.Skill)
	}
	if q.Shortlist {
		where = append(where, "sl.user_id IS NOT NULL")
	}
	args = append(args, q.Limit+1, q.Offset)
	// #nosec G202 -- only the fixed conditions above are joined; every value is bound with ?
	rows, err := r.db.QueryContext(ctx, `
		SELECT u.id, COALESCE(p.first_name, ''), COALESCE(p.last_name, ''),
		       COALESCE(pf.headline, ''), COALESCE(pf.summary, ''), sl.user_id IS NOT NULL,
		       (SELECT COUNT(*) FROM portfolio_projects pp WHERE pp.portfolio_id = pf.id),
		       (SELECT JSON_ARRAYAGG(pp.skill_tags) FROM portfolio_projects pp WHERE pp.portfolio_id = pf.id)
		  FROM portfolios pf
		  JOIN users u ON u.id = pf.user_id
		  JOIN roles ro ON ro.id = u.role_id
		  LEFT JOIN profiles p ON p.user_id = u.id
		  LEFT JOIN employer_shortlists sl ON sl.user_id = u.id AND sl.employer_id = ?
		 WHERE `+strings.Join(where, " AND ")+`
		 ORDER BY pf.id DESC
		 LIMIT ? OFFSET ?`, args...)
	if err != nil {
		return nil, fmt.Errorf("search talent: %w", err)
	}
	defer rows.Close()
	out := []Candidate{}
	for rows.Next() {
		var c Candidate
		var first, last string
		var tags sql.NullString
		if err := rows.Scan(&c.UserID, &first, &last, &c.Headline, &c.Summary, &c.Shortlisted, &c.ProjectCount, &tags); err != nil {
			return nil, err
		}
		c.DisplayName = displayName(first, last, c.UserID)
		c.Skills = mergeTags(tags.String)
		out = append(out, c)
	}
	return out, rows.Err()
}

// displayName shows the first name and the surname's initial only.
func displayName(first, last string, id int64) string {
	first = strings.TrimSpace(first)
	if first == "" {
		return fmt.Sprintf("ผู้เรียน #%d", id)
	}
	if l := []rune(strings.TrimSpace(last)); len(l) > 0 {
		return first + " " + string(l[0]) + "."
	}
	return first
}

// mergeTags flattens [[tags of project 1], [tags of project 2], ...] into
// a sorted, case-insensitively unique list.
func mergeTags(raw string) []string {
	var lists [][]string
	_ = json.Unmarshal([]byte(raw), &lists)
	seen := map[string]bool{}
	out := []string{}
	for _, list := range lists {
		for _, t := range list {
			t = strings.TrimSpace(t)
			if t == "" || seen[strings.ToLower(t)] {
				continue
			}
			seen[strings.ToLower(t)] = true
			out = append(out, t)
		}
	}
	sort.Slice(out, func(i, j int) bool { return strings.ToLower(out[i]) < strings.ToLower(out[j]) })
	return out
}

func (r *Repository) IsOpenToWork(ctx context.Context, userID int64) (bool, error) {
	var open bool
	err := r.db.QueryRowContext(ctx, `SELECT pf.open_to_work FROM portfolios pf
		JOIN users u ON u.id = pf.user_id JOIN roles ro ON ro.id = u.role_id
		WHERE pf.user_id = ? AND u.status = 'active' AND ro.code = 'learner'`, userID).Scan(&open)
	if errors.Is(err, sql.ErrNoRows) {
		return false, nil
	}
	return open, err
}

func (r *Repository) SetShortlisted(ctx context.Context, employerID, userID int64, on bool) error {
	var err error
	if on {
		_, err = r.db.ExecContext(ctx, `INSERT IGNORE INTO employer_shortlists (employer_id, user_id) VALUES (?, ?)`, employerID, userID)
	} else {
		_, err = r.db.ExecContext(ctx, `DELETE FROM employer_shortlists WHERE employer_id = ? AND user_id = ?`, employerID, userID)
	}
	return err
}
