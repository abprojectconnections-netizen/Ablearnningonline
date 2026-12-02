// Package talent lets employers find learners who opted in to being found
// ("open to work" on their portfolio) and keep a shortlist.
package talent

import "errors"

var (
	ErrNotEmployer = errors.New("this account is not linked to an employer")
	ErrNotFound    = errors.New("candidate not found or not open to work")
)

// Candidate is what an employer may see. No e-mail, phone or surname:
// contact goes through the platform.
type Candidate struct {
	UserID       int64    `json:"user_id"`
	DisplayName  string   `json:"display_name"`
	Headline     string   `json:"headline"`
	Summary      string   `json:"summary"`
	Skills       []string `json:"skills"`
	ProjectCount int      `json:"project_count"`
	Shortlisted  bool     `json:"shortlisted"`
}

type Query struct {
	Text      string // headline, summary, first name, project titles
	Skill     string // exact skill tag, case-insensitive
	Shortlist bool   // only this employer's shortlist
	Limit     int
	Offset    int
}

type Page struct {
	Items      []Candidate `json:"items"`
	NextOffset *int        `json:"next_offset"`
}
