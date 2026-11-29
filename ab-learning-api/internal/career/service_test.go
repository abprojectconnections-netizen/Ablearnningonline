package career

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

type fakeStore struct {
	have    map[string]bool
	courses map[string][]Course
}

func (f *fakeStore) paths() []Path {
	return []Path{{ID: 1, Title: "Backend", Skills: []Skill{{Name: "Go"}, {Name: "MySQL"}, {Name: "Docker"}}}}
}
func (f *fakeStore) Paths(context.Context) ([]Path, error) { return f.paths(), nil }
func (f *fakeStore) Path(_ context.Context, id int64) (Path, error) {
	if id != 1 {
		return Path{}, ErrNotFound
	}
	return f.paths()[0], nil
}
func (f *fakeStore) UserSkills(context.Context, int64) (map[string]bool, error) { return f.have, nil }
func (f *fakeStore) CoursesFor(_ context.Context, skill string, _ int) ([]Course, error) {
	return f.courses[skill], nil
}

func newFake() *fakeStore {
	return &fakeStore{
		have: map[string]bool{"go": true},
		courses: map[string][]Course{
			"MySQL":  {{ID: 7, Title: "MySQL basics", Skill: "MySQL"}, {ID: 8, Title: "Go + MySQL", Skill: "MySQL"}},
			"Docker": {{ID: 8, Title: "Go + MySQL", Skill: "Docker"}},
			"Go":     {{ID: 9, Title: "Go intro", Skill: "Go"}},
		},
	}
}

func TestListScoresWithoutDetails(t *testing.T) {
	items, err := NewService(newFake()).List(context.Background(), 1)
	if err != nil || len(items) != 1 {
		t.Fatalf("list = %+v, %v", items, err)
	}
	p := items[0]
	if p.SkillCount != 3 || p.HaveCount != 1 || p.ProgressPct != 33 || p.Skills != nil {
		t.Fatalf("scored path = %+v", p)
	}
}

func TestDetailMarksSkillsAndSuggestsCoursesOnce(t *testing.T) {
	p, err := NewService(newFake()).Detail(context.Background(), 1, 1)
	if err != nil {
		t.Fatal(err)
	}
	if !p.Skills[0].Have || p.Skills[1].Have {
		t.Fatalf("skills = %+v", p.Skills)
	}
	ids := []int64{}
	for _, c := range p.Courses {
		ids = append(ids, c.ID)
	}
	if len(ids) != 2 || ids[0] != 7 || ids[1] != 8 {
		t.Fatalf("courses = %v, want [7 8] (no course for a skill you have, no duplicates)", ids)
	}
	if _, err := NewService(newFake()).Detail(context.Background(), 1, 2); !errors.Is(err, ErrNotFound) {
		t.Fatalf("missing path: %v", err)
	}
}

type fakeVerifier struct{}

func (fakeVerifier) Verify(tok string) (int64, string, error) {
	if tok == "u1" {
		return 1, "LEARNER", nil
	}
	return 0, "", errors.New("bad token")
}

func TestHTTP(t *testing.T) {
	mux := http.NewServeMux()
	NewHandler(NewService(newFake())).RegisterRoutes(mux, platform.RequireAuth(fakeVerifier{}))
	srv := httptest.NewServer(mux)
	defer srv.Close()
	for _, c := range []struct {
		path, token string
		want        int
	}{
		{"/api/v1/career-paths", "", 401},
		{"/api/v1/career-paths", "u1", 200},
		{"/api/v1/career-paths/1", "u1", 200},
		{"/api/v1/career-paths/x", "u1", 400},
		{"/api/v1/career-paths/2", "u1", 404},
	} {
		req, _ := http.NewRequest("GET", srv.URL+c.path, nil)
		if c.token != "" {
			req.Header.Set("Authorization", "Bearer "+c.token)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		if resp.StatusCode != c.want {
			t.Errorf("%s: %d, want %d", c.path, resp.StatusCode, c.want)
		}
	}
}
