package portfolio

import "context"

type Service struct{ store Store }

func NewService(store Store) *Service { return &Service{store: store} }

func (s *Service) Get(ctx context.Context, userID int64) (Portfolio, error) {
	return s.store.Get(ctx, userID)
}

func (s *Service) SaveProfile(ctx context.Context, userID int64, in ProfileInput) (Portfolio, error) {
	in, err := in.clean()
	if err != nil {
		return Portfolio{}, err
	}
	if err := s.store.SaveProfile(ctx, userID, in); err != nil {
		return Portfolio{}, err
	}
	return s.store.Get(ctx, userID)
}

func (s *Service) AddProject(ctx context.Context, userID int64, in ProjectInput) (Portfolio, error) {
	in, err := in.clean()
	if err != nil {
		return Portfolio{}, err
	}
	n, err := s.store.CountProjects(ctx, userID)
	if err != nil {
		return Portfolio{}, err
	}
	if n >= MaxProjects {
		return Portfolio{}, ErrInvalid
	}
	if _, err := s.store.AddProject(ctx, userID, in); err != nil {
		return Portfolio{}, err
	}
	return s.store.Get(ctx, userID)
}

func (s *Service) UpdateProject(ctx context.Context, userID, id int64, in ProjectInput) (Portfolio, error) {
	in, err := in.clean()
	if err != nil {
		return Portfolio{}, err
	}
	if err := s.store.UpdateProject(ctx, userID, id, in); err != nil {
		return Portfolio{}, err
	}
	return s.store.Get(ctx, userID)
}

func (s *Service) DeleteProject(ctx context.Context, userID, id int64) (Portfolio, error) {
	if err := s.store.DeleteProject(ctx, userID, id); err != nil {
		return Portfolio{}, err
	}
	return s.store.Get(ctx, userID)
}
