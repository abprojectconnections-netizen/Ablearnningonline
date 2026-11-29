package career

import "context"

const coursesPerSkill = 2

type Service struct{ store Store }

func NewService(store Store) *Service { return &Service{store: store} }

// List returns every path scored for the learner, without skill details.
func (s *Service) List(ctx context.Context, userID int64) ([]Path, error) {
	paths, err := s.store.Paths(ctx)
	if err != nil {
		return nil, err
	}
	have, err := s.store.UserSkills(ctx, userID)
	if err != nil {
		return nil, err
	}
	out := make([]Path, 0, len(paths))
	for _, p := range paths {
		score(&p, have)
		p.Skills = nil
		out = append(out, p)
	}
	return out, nil
}

// Detail scores one path and suggests published courses for the skills the
// learner is still missing, each course once.
func (s *Service) Detail(ctx context.Context, userID, id int64) (Path, error) {
	p, err := s.store.Path(ctx, id)
	if err != nil {
		return Path{}, err
	}
	have, err := s.store.UserSkills(ctx, userID)
	if err != nil {
		return Path{}, err
	}
	score(&p, have)
	if p.Skills == nil {
		p.Skills = []Skill{}
	}
	p.Courses = []Course{}
	seen := map[int64]bool{}
	for _, sk := range p.Skills {
		if sk.Have {
			continue
		}
		courses, err := s.store.CoursesFor(ctx, sk.Name, coursesPerSkill)
		if err != nil {
			return Path{}, err
		}
		for _, c := range courses {
			if !seen[c.ID] {
				seen[c.ID] = true
				p.Courses = append(p.Courses, c)
			}
		}
	}
	return p, nil
}
