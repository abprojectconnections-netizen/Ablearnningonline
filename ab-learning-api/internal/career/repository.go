package career

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
)

type Store interface {
	Paths(ctx context.Context) ([]Path, error)
	Path(ctx context.Context, id int64) (Path, error)
	UserSkills(ctx context.Context, userID int64) (map[string]bool, error)
	CoursesFor(ctx context.Context, skill string, limit int) ([]Course, error)
}

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

func (r *Repository) skills(ctx context.Context, pathID int64) ([]Skill, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT s.name, COALESCE(s.category, ''), COALESCE(cps.required_level, 'intermediate')
		FROM career_path_skills cps JOIN skills s ON s.id = cps.skill_id
		WHERE cps.career_path_id = ? ORDER BY cps.id`, pathID)
	if err != nil {
		return nil, fmt.Errorf("path skills: %w", err)
	}
	defer rows.Close()
	var out []Skill
	for rows.Next() {
		var s Skill
		if err := rows.Scan(&s.Name, &s.Category, &s.RequiredLevel); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, rows.Err()
}

func (r *Repository) Paths(ctx context.Context) ([]Path, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT id, title, COALESCE(description, '') FROM career_paths ORDER BY id LIMIT 100`)
	if err != nil {
		return nil, fmt.Errorf("list career paths: %w", err)
	}
	var out []Path
	for rows.Next() {
		var p Path
		if err := rows.Scan(&p.ID, &p.Title, &p.Description); err != nil {
			_ = rows.Close()
			return nil, err
		}
		out = append(out, p)
	}
	_ = rows.Close()
	if err := rows.Err(); err != nil {
		return nil, err
	}
	for i := range out {
		if out[i].Skills, err = r.skills(ctx, out[i].ID); err != nil {
			return nil, err
		}
	}
	return out, nil
}

func (r *Repository) Path(ctx context.Context, id int64) (Path, error) {
	var p Path
	err := r.db.QueryRowContext(ctx, `SELECT id, title, COALESCE(description, '') FROM career_paths WHERE id = ?`, id).
		Scan(&p.ID, &p.Title, &p.Description)
	if errors.Is(err, sql.ErrNoRows) {
		return Path{}, ErrNotFound
	}
	if err != nil {
		return Path{}, err
	}
	p.Skills, err = r.skills(ctx, id)
	return p, err
}

func (r *Repository) UserSkills(ctx context.Context, userID int64) (map[string]bool, error) {
	have := map[string]bool{}
	rows, err := r.db.QueryContext(ctx, `SELECT COALESCE(pp.skill_tags, JSON_ARRAY())
		FROM portfolio_projects pp JOIN portfolios p ON p.id = pp.portfolio_id WHERE p.user_id = ?`, userID)
	if err != nil {
		return nil, fmt.Errorf("portfolio skills: %w", err)
	}
	for rows.Next() {
		var raw []byte
		if err := rows.Scan(&raw); err != nil {
			_ = rows.Close()
			return nil, err
		}
		var tags []string
		if json.Unmarshal(raw, &tags) == nil {
			for _, t := range tags {
				have[key(t)] = true
			}
		}
	}
	_ = rows.Close()

	rows, err = r.db.QueryContext(ctx, `SELECT skill_breakdown FROM quiz_attempts
		WHERE user_id = ? AND skill_breakdown IS NOT NULL`, userID)
	if err != nil {
		return nil, fmt.Errorf("quiz skills: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var raw []byte
		if err := rows.Scan(&raw); err != nil {
			return nil, err
		}
		var breakdown map[string]float64
		if json.Unmarshal(raw, &breakdown) == nil {
			for skill, pct := range breakdown {
				if pct >= PassPct {
					have[key(skill)] = true
				}
			}
		}
	}
	return have, rows.Err()
}

func (r *Repository) CoursesFor(ctx context.Context, skill string, limit int) ([]Course, error) {
	like := "%" + strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(skill) + "%"
	rows, err := r.db.QueryContext(ctx, `SELECT id, title FROM courses
		WHERE status = 'published' AND title LIKE ? ORDER BY id LIMIT ?`, like, limit)
	if err != nil {
		return nil, fmt.Errorf("courses for skill: %w", err)
	}
	defer rows.Close()
	var out []Course
	for rows.Next() {
		c := Course{Skill: skill}
		if err := rows.Scan(&c.ID, &c.Title); err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}
