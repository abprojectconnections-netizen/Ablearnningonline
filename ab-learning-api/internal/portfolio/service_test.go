package portfolio

import (
	"bytes"
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

type memStore struct {
	profiles map[int64]ProfileInput
	projects map[int64][]Project
	next     int64
}

func newMem() *memStore {
	return &memStore{profiles: map[int64]ProfileInput{}, projects: map[int64][]Project{}}
}

func (m *memStore) Get(_ context.Context, u int64) (Portfolio, error) {
	p := m.profiles[u]
	list := append([]Project{}, m.projects[u]...)
	return Portfolio{Headline: p.Headline, Summary: p.Summary, Projects: list}, nil
}
func (m *memStore) SaveProfile(_ context.Context, u int64, in ProfileInput) error {
	m.profiles[u] = in
	return nil
}
func (m *memStore) CountProjects(_ context.Context, u int64) (int, error) {
	return len(m.projects[u]), nil
}
func (m *memStore) AddProject(_ context.Context, u int64, in ProjectInput) (int64, error) {
	m.next++
	m.projects[u] = append(m.projects[u], Project{ID: m.next, Title: in.Title, Description: in.Description, SkillTags: in.SkillTags, ProjectURL: in.ProjectURL})
	return m.next, nil
}
func (m *memStore) UpdateProject(_ context.Context, u, id int64, in ProjectInput) error {
	for i, p := range m.projects[u] {
		if p.ID == id {
			m.projects[u][i] = Project{ID: id, Title: in.Title, Description: in.Description, SkillTags: in.SkillTags, ProjectURL: in.ProjectURL}
			return nil
		}
	}
	return ErrNotFound
}
func (m *memStore) DeleteProject(_ context.Context, u, id int64) error {
	for i, p := range m.projects[u] {
		if p.ID == id {
			m.projects[u] = append(m.projects[u][:i], m.projects[u][i+1:]...)
			return nil
		}
	}
	return ErrNotFound
}

func TestProjectInputCleaning(t *testing.T) {
	in, err := ProjectInput{
		Title:      "  Booking API ",
		SkillTags:  []string{" Go", "go", "", "MySQL"},
		ProjectURL: " https://github.com/x/y ",
	}.clean()
	if err != nil {
		t.Fatal(err)
	}
	if in.Title != "Booking API" || len(in.SkillTags) != 2 || in.SkillTags[1] != "MySQL" || in.ProjectURL != "https://github.com/x/y" {
		t.Fatalf("cleaned = %+v", in)
	}
	tooMany := make([]string, MaxTags+1)
	for i := range tooMany {
		tooMany[i] = strings.Repeat("t", i+1)
	}
	bad := []ProjectInput{
		{Title: " "},
		{Title: strings.Repeat("ก", MaxTitle+1)},
		{Title: "x", ProjectURL: "javascript:alert(1)"},
		{Title: "x", ProjectURL: "ftp://example.com"},
		{Title: "x", SkillTags: []string{strings.Repeat("a", MaxTag+1)}},
		{Title: "x", SkillTags: tooMany},
	}
	for i, b := range bad {
		if _, err := b.clean(); !errors.Is(err, ErrInvalid) {
			t.Errorf("case %d: err = %v, want ErrInvalid", i, err)
		}
	}
	if _, err := (ProfileInput{Summary: strings.Repeat("x", MaxSummary+1)}).clean(); !errors.Is(err, ErrInvalid) {
		t.Error("long summary must be refused")
	}
}

func TestProjectsAreLimitedAndPerUser(t *testing.T) {
	svc := NewService(newMem())
	ctx := context.Background()
	for i := 0; i < MaxProjects; i++ {
		if _, err := svc.AddProject(ctx, 1, ProjectInput{Title: "p"}); err != nil {
			t.Fatalf("project %d: %v", i+1, err)
		}
	}
	if _, err := svc.AddProject(ctx, 1, ProjectInput{Title: "one too many"}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("over the limit: %v", err)
	}
	if _, err := svc.UpdateProject(ctx, 2, 1, ProjectInput{Title: "steal"}); !errors.Is(err, ErrNotFound) {
		t.Fatalf("other user's project: %v", err)
	}
	if _, err := svc.DeleteProject(ctx, 2, 1); !errors.Is(err, ErrNotFound) {
		t.Fatalf("other user's delete: %v", err)
	}
	p, _ := svc.DeleteProject(ctx, 1, 1)
	if len(p.Projects) != MaxProjects-1 {
		t.Fatalf("after delete: %d projects", len(p.Projects))
	}
}

type fakeVerifier struct{}

func (fakeVerifier) Verify(tok string) (int64, string, error) {
	switch tok {
	case "u1":
		return 1, "LEARNER", nil
	case "u2":
		return 2, "LEARNER", nil
	}
	return 0, "", errors.New("bad token")
}

func TestHTTP(t *testing.T) {
	mux := http.NewServeMux()
	NewHandler(NewService(newMem())).RegisterRoutes(mux, platform.RequireAuth(fakeVerifier{}))
	srv := httptest.NewServer(mux)
	defer srv.Close()
	do := func(method, path, token, body string) int {
		req, _ := http.NewRequest(method, srv.URL+path, bytes.NewBufferString(body))
		req.Header.Set("Content-Type", "application/json")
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
	base := "/api/v1/me/portfolio"
	cases := []struct {
		name, method, path, token, body string
		want                            int
	}{
		{"anonymous", "GET", base, "", "", 401},
		{"empty portfolio", "GET", base, "u1", "", 200},
		{"save profile", "PUT", base, "u1", `{"headline":"Go dev","summary":"hi"}`, 200},
		{"bad project", "POST", base + "/projects", "u1", `{"title":""}`, 400},
		{"add project", "POST", base + "/projects", "u1", `{"title":"API","skill_tags":["Go"]}`, 201},
		{"update", "PUT", base + "/projects/1", "u1", `{"title":"API v2"}`, 200},
		{"update by other", "PUT", base + "/projects/1", "u2", `{"title":"x"}`, 404},
		{"bad id", "DELETE", base + "/projects/x", "u1", "", 400},
		{"delete by other", "DELETE", base + "/projects/1", "u2", "", 404},
		{"delete", "DELETE", base + "/projects/1", "u1", "", 200},
	}
	for _, c := range cases {
		if got := do(c.method, c.path, c.token, c.body); got != c.want {
			t.Errorf("%s: status %d, want %d", c.name, got, c.want)
		}
	}
}
