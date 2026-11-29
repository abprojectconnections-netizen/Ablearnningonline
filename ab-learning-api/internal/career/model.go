// Package career shows career paths and how far the learner is along one.
// A learner "has" a skill when it is a tag on one of their portfolio
// projects, or a quiz skill they scored at least PassPct in.
package career

import (
	"errors"
	"strings"
)

var ErrNotFound = errors.New("career path not found")

const PassPct = 60

type Skill struct {
	Name          string `json:"name"`
	Category      string `json:"category"`
	RequiredLevel string `json:"required_level"`
	Have          bool   `json:"have"`
}

type Course struct {
	ID    int64  `json:"id"`
	Title string `json:"title"`
	Skill string `json:"skill"`
}

type Path struct {
	ID          int64    `json:"id"`
	Title       string   `json:"title"`
	Description string   `json:"description"`
	SkillCount  int      `json:"skill_count"`
	HaveCount   int      `json:"have_count"`
	ProgressPct int      `json:"progress_pct"`
	Skills      []Skill  `json:"skills,omitempty"`
	Courses     []Course `json:"recommended_courses,omitempty"`
}

func key(s string) string { return strings.ToLower(strings.TrimSpace(s)) }

// score marks each skill the learner has and fills the counters.
func score(p *Path, have map[string]bool) {
	p.SkillCount, p.HaveCount = len(p.Skills), 0
	for i := range p.Skills {
		p.Skills[i].Have = have[key(p.Skills[i].Name)]
		if p.Skills[i].Have {
			p.HaveCount++
		}
	}
	if p.SkillCount > 0 {
		p.ProgressPct = p.HaveCount * 100 / p.SkillCount
	}
}
