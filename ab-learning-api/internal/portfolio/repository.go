package portfolio

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
)

type Store interface {
	Get(ctx context.Context, userID int64) (Portfolio, error)
	SaveProfile(ctx context.Context, userID int64, in ProfileInput) error
	CountProjects(ctx context.Context, userID int64) (int, error)
	AddProject(ctx context.Context, userID int64, in ProjectInput) (int64, error)
	// UpdateProject and DeleteProject return ErrNotFound for a project that
	// does not exist or belongs to someone else.
	UpdateProject(ctx context.Context, userID, id int64, in ProjectInput) error
	DeleteProject(ctx context.Context, userID, id int64) error
}

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

func (r *Repository) Get(ctx context.Context, userID int64) (Portfolio, error) {
	p := Portfolio{Projects: []Project{}}
	var id int64
	err := r.db.QueryRowContext(ctx, `SELECT id, COALESCE(headline, ''), COALESCE(summary, ''), open_to_work
		FROM portfolios WHERE user_id = ?`, userID).Scan(&id, &p.Headline, &p.Summary, &p.OpenToWork)
	if errors.Is(err, sql.ErrNoRows) {
		return p, nil // no portfolio yet means an empty one
	}
	if err != nil {
		return p, fmt.Errorf("get portfolio: %w", err)
	}
	rows, err := r.db.QueryContext(ctx, `SELECT id, title, COALESCE(description, ''),
		COALESCE(skill_tags, JSON_ARRAY()), COALESCE(project_url, '')
		FROM portfolio_projects WHERE portfolio_id = ? ORDER BY id DESC`, id)
	if err != nil {
		return p, fmt.Errorf("list projects: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var pr Project
		var tags []byte
		if err := rows.Scan(&pr.ID, &pr.Title, &pr.Description, &tags, &pr.ProjectURL); err != nil {
			return p, err
		}
		if err := json.Unmarshal(tags, &pr.SkillTags); err != nil || pr.SkillTags == nil {
			pr.SkillTags = []string{}
		}
		p.Projects = append(p.Projects, pr)
	}
	return p, rows.Err()
}

// ensure returns the user's portfolio id, creating the row on first use.
func (r *Repository) ensure(ctx context.Context, userID int64) (int64, error) {
	if _, err := r.db.ExecContext(ctx, `INSERT IGNORE INTO portfolios (user_id) VALUES (?)`, userID); err != nil {
		return 0, fmt.Errorf("create portfolio: %w", err)
	}
	var id int64
	err := r.db.QueryRowContext(ctx, `SELECT id FROM portfolios WHERE user_id = ?`, userID).Scan(&id)
	return id, err
}

func (r *Repository) SaveProfile(ctx context.Context, userID int64, in ProfileInput) error {
	var open sql.NullBool
	if in.OpenToWork != nil {
		open = sql.NullBool{Bool: *in.OpenToWork, Valid: true}
	}
	_, err := r.db.ExecContext(ctx, `INSERT INTO portfolios (user_id, headline, summary, open_to_work)
		VALUES (?, ?, ?, COALESCE(?, FALSE))
		ON DUPLICATE KEY UPDATE headline = VALUES(headline), summary = VALUES(summary),
		  open_to_work = COALESCE(?, open_to_work)`,
		userID, in.Headline, in.Summary, open, open)
	return err
}

func (r *Repository) CountProjects(ctx context.Context, userID int64) (int, error) {
	var n int
	err := r.db.QueryRowContext(ctx, `SELECT COUNT(*) FROM portfolio_projects pp
		JOIN portfolios p ON p.id = pp.portfolio_id WHERE p.user_id = ?`, userID).Scan(&n)
	return n, err
}

func tagsJSON(tags []string) (string, error) {
	b, err := json.Marshal(tags)
	return string(b), err
}

func (r *Repository) AddProject(ctx context.Context, userID int64, in ProjectInput) (int64, error) {
	pid, err := r.ensure(ctx, userID)
	if err != nil {
		return 0, err
	}
	tags, err := tagsJSON(in.SkillTags)
	if err != nil {
		return 0, err
	}
	res, err := r.db.ExecContext(ctx, `INSERT INTO portfolio_projects (portfolio_id, title, description, skill_tags, project_url)
		VALUES (?, ?, ?, ?, NULLIF(?, ''))`, pid, in.Title, in.Description, tags, in.ProjectURL)
	if err != nil {
		return 0, fmt.Errorf("add project: %w", err)
	}
	return res.LastInsertId()
}

// owned is the ownership check every project write goes through.
const owned = `id = ? AND portfolio_id = (SELECT id FROM portfolios WHERE user_id = ?)`

func (r *Repository) exists(ctx context.Context, userID, id int64) error {
	var one int
	err := r.db.QueryRowContext(ctx, `SELECT 1 FROM portfolio_projects WHERE `+owned, id, userID).Scan(&one)
	if errors.Is(err, sql.ErrNoRows) {
		return ErrNotFound
	}
	return err
}

func (r *Repository) UpdateProject(ctx context.Context, userID, id int64, in ProjectInput) error {
	if err := r.exists(ctx, userID, id); err != nil {
		return err
	}
	tags, err := tagsJSON(in.SkillTags)
	if err != nil {
		return err
	}
	_, err = r.db.ExecContext(ctx, `UPDATE portfolio_projects
		SET title = ?, description = ?, skill_tags = ?, project_url = NULLIF(?, '')
		WHERE `+owned, in.Title, in.Description, tags, in.ProjectURL, id, userID)
	return err
}

func (r *Repository) DeleteProject(ctx context.Context, userID, id int64) error {
	res, err := r.db.ExecContext(ctx, `DELETE FROM portfolio_projects WHERE `+owned, id, userID)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n == 0 {
		return ErrNotFound
	}
	return nil
}
