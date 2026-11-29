package jobs

import (
	"bytes"
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

func TestMatchScore(t *testing.T) {
	if matchScore(nil, []string{"Go"}) != nil {
		t.Fatal("a job without skills has no score")
	}
	got := matchScore([]string{"Go", "go", "MySQL", "Docker"}, []string{" go ", "mysql"})
	if got == nil || *got != 66.66 {
		t.Fatalf("score = %v, want 66.66 (2 of 3 distinct skills)", got)
	}
	if s := matchScore([]string{"Go"}, nil); s == nil || *s != 0 {
		t.Fatalf("no portfolio tags: %v, want 0", s)
	}
}

type fakeStore struct {
	jobs     map[int64]*Job
	owner    map[int64]int64
	apps     map[[2]int64]Job
	projects map[int64][]string // user -> tags; key present = has projects
	notified int
}

func newFake() *fakeStore {
	return &fakeStore{
		jobs: map[int64]*Job{
			1: {ID: 1, Title: "Go dev", SkillTags: []string{"Go", "MySQL"}, Status: "open"},
			2: {ID: 2, Title: "Closed", Status: "closed"},
		},
		owner:    map[int64]int64{1: 50, 2: 50},
		apps:     map[[2]int64]Job{},
		projects: map[int64][]string{10: {"Go"}},
	}
}

func (f *fakeStore) view(u int64, j Job) Job {
	if a, ok := f.apps[[2]int64{u, j.ID}]; ok {
		j.Applied, j.AppliedStatus, j.MatchScore = true, "submitted", a.MatchScore
	}
	return j
}
func (f *fakeStore) List(_ context.Context, u int64, _ string) ([]Job, error) {
	var out []Job
	for _, j := range f.jobs {
		if j.Status == "open" {
			out = append(out, f.view(u, *j))
		}
	}
	return out, nil
}
func (f *fakeStore) Get(_ context.Context, u, id int64) (Job, error) {
	j, ok := f.jobs[id]
	if !ok {
		return Job{}, ErrNotFound
	}
	return f.view(u, *j), nil
}
func (f *fakeStore) MyApplications(_ context.Context, u int64) ([]Job, error) {
	var out []Job
	for k := range f.apps {
		if k[0] == u {
			out = append(out, f.view(u, *f.jobs[k[1]]))
		}
	}
	return out, nil
}
func (f *fakeStore) PortfolioTags(_ context.Context, u int64) (int64, int, []string, error) {
	tags, ok := f.projects[u]
	if !ok {
		return 0, 0, nil, nil
	}
	return 99, 1, tags, nil
}
func (f *fakeStore) JobOwner(_ context.Context, id int64) (int64, error) { return f.owner[id], nil }
func (f *fakeStore) Apply(_ context.Context, u, id, _ int64, score *float64, _ string) error {
	k := [2]int64{u, id}
	if _, ok := f.apps[k]; ok {
		return ErrAlreadyIn
	}
	f.apps[k] = Job{MatchScore: score}
	f.notified++
	return nil
}

func TestApplyRules(t *testing.T) {
	store := newFake()
	svc := NewService(store)
	ctx := context.Background()

	if _, err := svc.Apply(ctx, 11, 1); !errors.Is(err, ErrNoPortfolio) {
		t.Fatalf("no portfolio: %v", err)
	}
	if _, err := svc.Apply(ctx, 10, 2); !errors.Is(err, ErrClosed) {
		t.Fatalf("closed job: %v", err)
	}
	store.projects[50] = []string{"Go"}
	if _, err := svc.Apply(ctx, 50, 1); !errors.Is(err, ErrOwnJob) {
		t.Fatalf("own job: %v", err)
	}
	if _, err := svc.Apply(ctx, 10, 99); !errors.Is(err, ErrNotFound) {
		t.Fatalf("missing job: %v", err)
	}

	preview, _ := svc.Detail(ctx, 10, 1)
	if preview.MatchScore == nil || *preview.MatchScore != 50 || preview.Applied {
		t.Fatalf("preview = %+v", preview)
	}
	j, err := svc.Apply(ctx, 10, 1)
	if err != nil || !j.Applied || j.MatchScore == nil || *j.MatchScore != 50 {
		t.Fatalf("apply = %+v, %v", j, err)
	}
	if _, err := svc.Apply(ctx, 10, 1); !errors.Is(err, ErrAlreadyIn) {
		t.Fatalf("second apply: %v", err)
	}
	if store.notified != 1 {
		t.Fatalf("employer notified %d times, want 1", store.notified)
	}
	mine, _ := svc.Mine(ctx, 10)
	if len(mine) != 1 || mine[0].ID != 1 {
		t.Fatalf("my applications = %+v", mine)
	}
	empty, _ := svc.Mine(ctx, 11)
	if empty == nil {
		t.Fatal("no applications must be [] not null")
	}
}

type fakeVerifier struct{}

func (fakeVerifier) Verify(tok string) (int64, string, error) {
	if tok == "u10" {
		return 10, "LEARNER", nil
	}
	return 0, "", errors.New("bad token")
}

func TestHTTP(t *testing.T) {
	mux := http.NewServeMux()
	NewHandler(NewService(newFake())).RegisterRoutes(mux, platform.RequireAuth(fakeVerifier{}))
	srv := httptest.NewServer(mux)
	defer srv.Close()
	do := func(method, path, token string) int {
		req, _ := http.NewRequest(method, srv.URL+path, bytes.NewBuffer(nil))
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		return resp.StatusCode
	}
	cases := []struct {
		name, method, path, token string
		want                      int
	}{
		{"anonymous", "GET", "/api/v1/jobs", "", 401},
		{"list", "GET", "/api/v1/jobs?q=go", "u10", 200},
		{"detail", "GET", "/api/v1/jobs/1", "u10", 200},
		{"bad id", "GET", "/api/v1/jobs/x", "u10", 400},
		{"missing", "GET", "/api/v1/jobs/77", "u10", 404},
		{"apply closed", "POST", "/api/v1/jobs/2/apply", "u10", 409},
		{"apply", "POST", "/api/v1/jobs/1/apply", "u10", 201},
		{"apply again", "POST", "/api/v1/jobs/1/apply", "u10", 409},
		{"mine", "GET", "/api/v1/me/applications", "u10", 200},
	}
	for _, c := range cases {
		if got := do(c.method, c.path, c.token); got != c.want {
			t.Errorf("%s: status %d, want %d", c.name, got, c.want)
		}
	}
}
