// Package jobs is the learner side of the job board: browse open jobs,
// apply with your portfolio and follow your applications. Employers post
// jobs and review applicants in package employer.
package jobs

import (
	"errors"
	"strings"
	"time"
)

var (
	ErrNotFound    = errors.New("job not found")
	ErrClosed      = errors.New("this job is no longer accepting applications")
	ErrNoPortfolio = errors.New("add at least one project to your portfolio before applying")
	ErrAlreadyIn   = errors.New("you have already applied to this job")
	ErrOwnJob      = errors.New("you cannot apply to your own job")
)

const (
	MaxQueryLen     = 100
	ApplicationsMin = 10 // applications per user per minute
)

type Job struct {
	ID             int64      `json:"id"`
	Title          string     `json:"title"`
	Company        string     `json:"company"`
	Description    string     `json:"description,omitempty"`
	Requirements   string     `json:"requirements,omitempty"`
	SkillTags      []string   `json:"skill_tags"`
	Location       string     `json:"location"`
	Remote         bool       `json:"is_remote"`
	SalaryMin      *float64   `json:"salary_min,omitempty"`
	SalaryMax      *float64   `json:"salary_max,omitempty"`
	EmploymentType string     `json:"employment_type"`
	Status         string     `json:"status"`
	CreatedAt      time.Time  `json:"created_at"`
	Applied        bool       `json:"applied"`
	AppliedStatus  string     `json:"application_status,omitempty"`
	MatchScore     *float64   `json:"match_score,omitempty"`
	AppliedAt      *time.Time `json:"applied_at,omitempty"`
}

// matchScore is the share (0-100) of the job's skills found among the
// learner's portfolio tags, ignoring case. A job without skills has none.
func matchScore(jobSkills, mine []string) *float64 {
	if len(jobSkills) == 0 {
		return nil
	}
	have := map[string]bool{}
	for _, t := range mine {
		have[strings.ToLower(strings.TrimSpace(t))] = true
	}
	hit, total := 0, 0
	seen := map[string]bool{}
	for _, s := range jobSkills {
		k := strings.ToLower(strings.TrimSpace(s))
		if k == "" || seen[k] {
			continue
		}
		seen[k] = true
		total++
		if have[k] {
			hit++
		}
	}
	if total == 0 {
		return nil
	}
	v := float64(hit*10000/total) / 100 // two decimals, no float drift
	return &v
}
