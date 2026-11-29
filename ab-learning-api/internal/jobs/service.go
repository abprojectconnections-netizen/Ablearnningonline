package jobs

import (
	"context"
	"strings"
)

type Service struct{ store Store }

func NewService(store Store) *Service { return &Service{store: store} }

func nonNil(in []Job) []Job {
	if in == nil {
		return []Job{}
	}
	return in
}

func (s *Service) List(ctx context.Context, userID int64, query string) ([]Job, error) {
	query = strings.TrimSpace(query)
	if r := []rune(query); len(r) > MaxQueryLen {
		query = string(r[:MaxQueryLen])
	}
	items, err := s.store.List(ctx, userID, query)
	return nonNil(items), err
}

// Detail adds the learner's expected match score to a job they have not
// applied to yet, so they can see it before applying.
func (s *Service) Detail(ctx context.Context, userID, id int64) (Job, error) {
	j, err := s.store.Get(ctx, userID, id)
	if err != nil {
		return Job{}, err
	}
	if !j.Applied {
		_, _, tags, err := s.store.PortfolioTags(ctx, userID)
		if err != nil {
			return Job{}, err
		}
		j.MatchScore = matchScore(j.SkillTags, tags)
	}
	return j, nil
}

func (s *Service) Mine(ctx context.Context, userID int64) ([]Job, error) {
	items, err := s.store.MyApplications(ctx, userID)
	return nonNil(items), err
}

func (s *Service) Apply(ctx context.Context, userID, id int64) (Job, error) {
	j, err := s.store.Get(ctx, userID, id)
	if err != nil {
		return Job{}, err
	}
	if j.Applied {
		return Job{}, ErrAlreadyIn
	}
	if j.Status != "open" {
		return Job{}, ErrClosed
	}
	owner, err := s.store.JobOwner(ctx, id)
	if err != nil {
		return Job{}, err
	}
	if owner == userID {
		return Job{}, ErrOwnJob
	}
	pid, projects, tags, err := s.store.PortfolioTags(ctx, userID)
	if err != nil {
		return Job{}, err
	}
	if projects == 0 {
		return Job{}, ErrNoPortfolio
	}
	if err := s.store.Apply(ctx, userID, id, pid, matchScore(j.SkillTags, tags), j.Title); err != nil {
		return Job{}, err
	}
	return s.store.Get(ctx, userID, id)
}
