package settings

import (
	"context"
	"fmt"
	"reflect"
	"strings"
)

const (
	DefaultAuditLimit = 50
	MaxAuditLimit     = 200
)

type Service struct{ store Store }

func NewService(store Store) *Service { return &Service{store: store} }

// List returns every known setting, with its default when none is stored.
func (s *Service) List(ctx context.Context) ([]Setting, error) {
	stored, err := s.store.Load(ctx)
	if err != nil {
		return nil, err
	}
	out := make([]Setting, 0, len(Definitions))
	for _, d := range Definitions {
		set := Setting{Key: d.Key, Label: d.Label, Value: d.Default, IsDefault: true}
		if st, ok := stored[d.Key]; ok {
			if v, err := d.Normalise(st.Value); err == nil {
				at := st.UpdatedAt
				set.Value, set.IsDefault, set.UpdatedAt, set.UpdatedBy = v, false, &at, st.UpdatedBy
			}
		}
		out = append(out, set)
	}
	return out, nil
}

// Update validates every value first, so a bad one changes nothing, then
// saves only the values that differ from the current ones.
func (s *Service) Update(ctx context.Context, actorID int64, in map[string]any) ([]Setting, error) {
	if len(in) == 0 {
		return nil, fmt.Errorf("%w: nothing to change", ErrInvalid)
	}
	current, err := s.List(ctx)
	if err != nil {
		return nil, err
	}
	now := map[string]any{}
	for _, c := range current {
		now[c.Key] = c.Value
	}
	values := map[string]any{}
	changes := map[string]any{}
	for key, raw := range in {
		d, ok := definition(key)
		if !ok {
			return nil, fmt.Errorf("%w: unknown setting %q", ErrInvalid, key)
		}
		v, err := d.Normalise(raw)
		if err != nil {
			return nil, fmt.Errorf("%s: %w", key, err)
		}
		if !reflect.DeepEqual(asComparable(now[key]), asComparable(v)) {
			values[key] = v
			changes[key] = map[string]any{"from": now[key], "to": v}
		}
	}
	if len(values) > 0 {
		if err := s.store.Save(ctx, actorID, values, changes); err != nil {
			return nil, err
		}
	}
	return s.List(ctx)
}

// asComparable lets 200 (int) equal 200.0 (float64 from JSON).
func asComparable(v any) any {
	if i, ok := v.(int); ok {
		return float64(i)
	}
	return v
}

func (s *Service) Audit(ctx context.Context, action string, before int64, limit int) (*AuditPage, error) {
	if limit <= 0 {
		limit = DefaultAuditLimit
	}
	if limit > MaxAuditLimit {
		limit = MaxAuditLimit
	}
	action = strings.TrimSpace(action)
	if len(action) > 100 {
		return nil, ErrInvalid
	}
	items, err := s.store.Audit(ctx, AuditFilter{Action: action, Before: before, Limit: limit})
	if err != nil {
		return nil, err
	}
	page := &AuditPage{Items: items}
	if page.Items == nil {
		page.Items = []AuditEntry{}
	}
	if len(items) == limit {
		page.NextBefore = items[len(items)-1].ID
	}
	return page, nil
}
