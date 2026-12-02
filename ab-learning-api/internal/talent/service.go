package talent

import (
	"context"
	"strings"
	"unicode/utf8"
)

const (
	DefaultLimit = 20
	MaxLimit     = 50
	maxQueryLen  = 100
)

type Service struct{ store Store }

func NewService(store Store) *Service { return &Service{store: store} }

func (s *Service) Search(ctx context.Context, userID int64, q Query) (Page, error) {
	employerID, err := s.store.EmployerID(ctx, userID)
	if err != nil {
		return Page{}, err
	}
	q.Text = clip(strings.TrimSpace(q.Text))
	q.Skill = clip(strings.TrimSpace(q.Skill))
	if q.Limit <= 0 {
		q.Limit = DefaultLimit
	}
	if q.Limit > MaxLimit {
		q.Limit = MaxLimit
	}
	if q.Offset < 0 {
		q.Offset = 0
	}
	items, err := s.store.Search(ctx, employerID, q)
	if err != nil {
		return Page{}, err
	}
	page := Page{Items: items}
	if len(items) > q.Limit {
		page.Items = items[:q.Limit]
		next := q.Offset + q.Limit
		page.NextOffset = &next
	}
	return page, nil
}

// Shortlist adds or removes a candidate. Only learners who are open to work
// can be shortlisted, so turning the flag off also hides them from search.
func (s *Service) Shortlist(ctx context.Context, userID, candidateID int64, on bool) error {
	employerID, err := s.store.EmployerID(ctx, userID)
	if err != nil {
		return err
	}
	if on {
		open, err := s.store.IsOpenToWork(ctx, candidateID)
		if err != nil {
			return err
		}
		if !open {
			return ErrNotFound
		}
	}
	return s.store.SetShortlisted(ctx, employerID, candidateID, on)
}

func clip(v string) string {
	if utf8.RuneCountInString(v) <= maxQueryLen {
		return v
	}
	return string([]rune(v)[:maxQueryLen])
}
