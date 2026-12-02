package talent

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

type memStore struct {
	employers  map[int64]int64 // user -> employer
	open       map[int64]bool
	shortlists map[int64]map[int64]bool
	lastQuery  Query
	rows       int
}

func newMem() *memStore {
	return &memStore{
		employers:  map[int64]int64{10: 100},
		open:       map[int64]bool{1: true, 2: false},
		shortlists: map[int64]map[int64]bool{},
		rows:       3,
	}
}

func (m *memStore) EmployerID(_ context.Context, u int64) (int64, error) {
	if id, ok := m.employers[u]; ok {
		return id, nil
	}
	return 0, ErrNotEmployer
}

func (m *memStore) Search(_ context.Context, _ int64, q Query) ([]Candidate, error) {
	m.lastQuery = q
	out := []Candidate{}
	for i := 0; i < m.rows && i < q.Limit+1; i++ {
		out = append(out, Candidate{UserID: int64(i + 1)})
	}
	return out, nil
}

func (m *memStore) IsOpenToWork(_ context.Context, u int64) (bool, error) { return m.open[u], nil }

func (m *memStore) SetShortlisted(_ context.Context, e, u int64, on bool) error {
	if m.shortlists[e] == nil {
		m.shortlists[e] = map[int64]bool{}
	}
	m.shortlists[e][u] = on
	return nil
}

func TestSearchPagingAndLimits(t *testing.T) {
	ctx := context.Background()
	mem := newMem()
	svc := NewService(mem)

	page, err := svc.Search(ctx, 10, Query{Limit: 2})
	if err != nil || len(page.Items) != 2 || page.NextOffset == nil || *page.NextOffset != 2 {
		t.Fatalf("first page: %+v %v", page, err)
	}
	page, _ = svc.Search(ctx, 10, Query{Limit: 5})
	if len(page.Items) != 3 || page.NextOffset != nil {
		t.Fatalf("last page: %+v", page)
	}
	_, _ = svc.Search(ctx, 10, Query{Limit: 999, Offset: -4, Text: "  go  "})
	if mem.lastQuery.Limit != MaxLimit || mem.lastQuery.Offset != 0 || mem.lastQuery.Text != "go" {
		t.Fatalf("normalised query: %+v", mem.lastQuery)
	}
	long := make([]rune, 300)
	for i := range long {
		long[i] = 'ก'
	}
	_, _ = svc.Search(ctx, 10, Query{Text: string(long)})
	if n := len([]rune(mem.lastQuery.Text)); n != maxQueryLen {
		t.Fatalf("query clipped to %d runes", n)
	}
	if _, err := svc.Search(ctx, 99, Query{}); !errors.Is(err, ErrNotEmployer) {
		t.Fatalf("not an employer: %v", err)
	}
}

func TestShortlistOnlyOpenToWork(t *testing.T) {
	ctx := context.Background()
	mem := newMem()
	svc := NewService(mem)
	if err := svc.Shortlist(ctx, 10, 1, true); err != nil || !mem.shortlists[100][1] {
		t.Fatalf("add: %v", err)
	}
	if err := svc.Shortlist(ctx, 10, 2, true); !errors.Is(err, ErrNotFound) {
		t.Fatalf("learner not open to work: %v", err)
	}
	// Removing always works, even after the learner opts out.
	mem.open[1] = false
	if err := svc.Shortlist(ctx, 10, 1, false); err != nil || mem.shortlists[100][1] {
		t.Fatalf("remove: %v", err)
	}
}

func TestDisplayNameAndTags(t *testing.T) {
	if got := displayName("Somchai", "Jaidee", 7); got != "Somchai J." {
		t.Errorf("displayName = %q", got)
	}
	if got := displayName("สมชาย", "ใจดี", 7); got != "สมชาย ใ." {
		t.Errorf("thai displayName = %q", got)
	}
	if got := displayName("", "", 7); got != "ผู้เรียน #7" {
		t.Errorf("empty name = %q", got)
	}
	got := mergeTags(`[["Go","SQL"],["go","Flutter",""],null]`)
	want := []string{"Flutter", "Go", "SQL"}
	b, _ := json.Marshal(got)
	if string(b) != `["Flutter","Go","SQL"]` {
		t.Errorf("mergeTags = %s, want %v", b, want)
	}
	if len(mergeTags("")) != 0 {
		t.Error("no projects means no skills")
	}
}

type fakeVerifier struct{}

func (fakeVerifier) Verify(tok string) (int64, string, error) {
	switch tok {
	case "employer":
		return 10, "EMPLOYER", nil
	case "learner":
		return 1, "LEARNER", nil
	}
	return 0, "", errors.New("bad token")
}

func TestHTTPEmployerOnly(t *testing.T) {
	mux := http.NewServeMux()
	NewHandler(NewService(newMem())).RegisterRoutes(mux, platform.RequireAuth(fakeVerifier{}))
	do := func(method, path, token string) int {
		req := httptest.NewRequest(method, path, nil)
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec.Code
	}
	if got := do("GET", "/api/v1/employer/talent?q=go", "employer"); got != http.StatusOK {
		t.Errorf("employer search: %d", got)
	}
	if got := do("GET", "/api/v1/employer/talent", "learner"); got != http.StatusForbidden {
		t.Errorf("learner search: %d", got)
	}
	if got := do("PUT", "/api/v1/employer/talent/1/shortlist", "employer"); got != http.StatusOK {
		t.Errorf("shortlist: %d", got)
	}
	if got := do("PUT", "/api/v1/employer/talent/2/shortlist", "employer"); got != http.StatusNotFound {
		t.Errorf("shortlist hidden learner: %d", got)
	}
	if got := do("DELETE", "/api/v1/employer/talent/abc/shortlist", "employer"); got != http.StatusBadRequest {
		t.Errorf("bad id: %d", got)
	}
}
