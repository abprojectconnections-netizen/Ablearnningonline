package settings

import (
	"context"
	"fmt"
	"log"
	"reflect"
	"strings"
	"sync"
	"time"
)

const (
	DefaultAuditLimit = 50
	MaxAuditLimit     = 200
)

// CacheTTL is how long enforcement reads (maintenance mode, registration,
// upload limit) reuse the last loaded values. A change made through Update
// clears the cache at once on this instance.
const CacheTTL = 10 * time.Second

type Service struct {
	store Store
	now   func() time.Time

	mu       sync.Mutex
	cached   map[string]any
	cachedAt time.Time
}

func NewService(store Store) *Service { return &Service{store: store, now: time.Now} }

// Values returns every setting's effective value, cached for CacheTTL.
// If the database cannot be read and nothing is cached, the defaults are
// used so the platform stays open (maintenance off, registration on).
func (s *Service) Values(ctx context.Context) map[string]any {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.cached != nil && s.now().Sub(s.cachedAt) < CacheTTL {
		return s.cached
	}
	items, err := s.List(ctx)
	if err != nil {
		log.Printf("settings: load failed: %v", err)
		if s.cached != nil {
			return s.cached
		}
		items = nil
		for _, d := range Definitions {
			items = append(items, Setting{Key: d.Key, Value: d.Default})
		}
	}
	out := make(map[string]any, len(items))
	for _, it := range items {
		out[it.Key] = it.Value
	}
	s.cached, s.cachedAt = out, s.now()
	return out
}

func (s *Service) invalidate() {
	s.mu.Lock()
	s.cached = nil
	s.mu.Unlock()
}

// Bool reads a boolean setting; unknown or mistyped values read as false.
func (s *Service) Bool(ctx context.Context, key string) bool {
	b, _ := s.Values(ctx)[key].(bool)
	return b
}

// Int reads a whole-number setting; unknown or mistyped values read as 0.
func (s *Service) Int(ctx context.Context, key string) int {
	switch v := s.Values(ctx)[key].(type) {
	case int:
		return v
	case float64:
		return int(v)
	}
	return 0
}

// Public is the subset any visitor may read, e.g. so the app can hide
// sign-up or show a maintenance notice.
func (s *Service) Public(ctx context.Context) map[string]any {
	v := s.Values(ctx)
	out := map[string]any{}
	for _, k := range []string{"platform_name", "support_email", "default_language", "allow_registration", "maintenance_mode"} {
		out[k] = v[k]
	}
	return out
}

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
		s.invalidate()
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
