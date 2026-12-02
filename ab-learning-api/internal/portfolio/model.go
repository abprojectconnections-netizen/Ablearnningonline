// Package portfolio is the learner's own showcase: a headline, a summary and
// projects with skill tags and a link. Only the owner reads or writes it
// here; employers see it through job applications.
package portfolio

import (
	"errors"
	"net/url"
	"strings"
)

var (
	ErrNotFound = errors.New("project not found")
	ErrInvalid  = errors.New("invalid portfolio data")
)

const (
	MaxHeadline    = 200
	MaxSummary     = 2000
	MaxTitle       = 200
	MaxDescription = 2000
	MaxTags        = 10
	MaxTag         = 30
	MaxProjects    = 30
)

type Project struct {
	ID          int64    `json:"id"`
	Title       string   `json:"title"`
	Description string   `json:"description"`
	SkillTags   []string `json:"skill_tags"`
	ProjectURL  string   `json:"project_url"`
}

type Portfolio struct {
	Headline string `json:"headline"`
	Summary  string `json:"summary"`
	// OpenToWork lets employers find this portfolio in talent search.
	OpenToWork bool      `json:"open_to_work"`
	Projects   []Project `json:"projects"`
}

type ProfileInput struct {
	Headline string `json:"headline"`
	Summary  string `json:"summary"`
	// OpenToWork: nil keeps the current choice.
	OpenToWork *bool `json:"open_to_work"`
}

type ProjectInput struct {
	Title       string   `json:"title"`
	Description string   `json:"description"`
	SkillTags   []string `json:"skill_tags"`
	ProjectURL  string   `json:"project_url"`
}

func fits(s string, max int) bool { return len([]rune(s)) <= max }

func (in ProfileInput) clean() (ProfileInput, error) {
	in.Headline, in.Summary = strings.TrimSpace(in.Headline), strings.TrimSpace(in.Summary)
	if !fits(in.Headline, MaxHeadline) || !fits(in.Summary, MaxSummary) {
		return in, ErrInvalid
	}
	return in, nil
}

// clean trims every field, drops blank and duplicate tags (case-insensitive)
// and accepts only an empty link or an absolute http(s) URL.
func (in ProjectInput) clean() (ProjectInput, error) {
	in.Title = strings.TrimSpace(in.Title)
	in.Description = strings.TrimSpace(in.Description)
	in.ProjectURL = strings.TrimSpace(in.ProjectURL)
	if in.Title == "" || !fits(in.Title, MaxTitle) || !fits(in.Description, MaxDescription) {
		return in, ErrInvalid
	}
	if in.ProjectURL != "" {
		u, err := url.Parse(in.ProjectURL)
		if err != nil || (u.Scheme != "https" && u.Scheme != "http") || u.Host == "" || len(in.ProjectURL) > 500 {
			return in, ErrInvalid
		}
	}
	seen := map[string]bool{}
	tags := []string{}
	for _, t := range in.SkillTags {
		t = strings.TrimSpace(t)
		if t == "" || seen[strings.ToLower(t)] {
			continue
		}
		if !fits(t, MaxTag) {
			return in, ErrInvalid
		}
		seen[strings.ToLower(t)] = true
		tags = append(tags, t)
	}
	if len(tags) > MaxTags {
		return in, ErrInvalid
	}
	in.SkillTags = tags
	return in, nil
}
