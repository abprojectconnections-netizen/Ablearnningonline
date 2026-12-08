package tutor

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

type fakeStore struct {
	calls    []string
	saved    []string
	fail     string
	progress []CourseProgress
	matches  []LessonMatch
	terms    []string
}

func (f *fakeStore) hit(name string) error {
	f.calls = append(f.calls, name)
	if f.fail == name {
		return errors.New("db down")
	}
	return nil
}

func (f *fakeStore) FirstName(context.Context, int64) (string, error) {
	return "Ploy", f.hit("FirstName")
}
func (f *fakeStore) InProgress(context.Context, int64, int) ([]CourseProgress, error) {
	return f.progress, f.hit("InProgress")
}
func (f *fakeStore) SearchLessons(_ context.Context, _ int64, terms []string, _ int) ([]LessonMatch, error) {
	f.terms = terms
	return f.matches, f.hit("SearchLessons")
}
func (f *fakeStore) RandomQuestion(context.Context, int64) (*QuizQuestion, error) {
	return nil, f.hit("RandomQuestion")
}
func (f *fakeStore) Suggest(context.Context, int64, int) ([]CourseSuggestion, error) {
	return nil, f.hit("Suggest")
}
func (f *fakeStore) CareerTitles(context.Context, int) ([]string, error) {
	return []string{"Data Analyst"}, f.hit("CareerTitles")
}
func (f *fakeStore) SaveExchange(_ context.Context, _ int64, msg, reply string) (int64, error) {
	f.saved = append(f.saved, msg, reply)
	return 9, f.hit("SaveExchange")
}

func TestAskGathersOnlyWhatTheIntentNeeds(t *testing.T) {
	cases := map[string][]string{
		"help":          {"FirstName", "SaveExchange"},
		"progress":      {"InProgress", "Suggest", "SaveExchange"}, // no courses -> suggestions
		"quiz_me":       {"RandomQuestion", "SaveExchange"},
		"career_advice": {"CareerTitles", "Suggest", "SaveExchange"},
		"explain":       {"SearchLessons", "SaveExchange"},
	}
	for action, want := range cases {
		store := &fakeStore{}
		ans, err := NewService(store).Ask(context.Background(), 7, "hello there", action)
		if err != nil {
			t.Fatalf("%s: %v", action, err)
		}
		if strings.Join(store.calls, ",") != strings.Join(want, ",") {
			t.Errorf("%s: calls %v, want %v", action, store.calls, want)
		}
		if ans.ConversationID != 9 || ans.Reply == "" || string(ans.Intent) != action {
			t.Errorf("%s: answer %+v", action, ans)
		}
		if store.saved[0] != "hello there" || store.saved[1] != ans.Reply {
			t.Errorf("%s: saved %v", action, store.saved)
		}
	}
	store := &fakeStore{progress: []CourseProgress{{CourseTitle: "Go", ProgressPct: 10}}}
	if _, err := NewService(store).Ask(context.Background(), 7, "เรียนต่อ", ""); err != nil {
		t.Fatal(err)
	}
	if strings.Join(store.calls, ",") != "InProgress,SaveExchange" {
		t.Errorf("with courses, no suggestions: %v", store.calls)
	}
}

func TestAskValidatesAndReportsStoreErrors(t *testing.T) {
	svc := NewService(&fakeStore{})
	for _, bad := range []struct{ msg, action string }{
		{"", ""}, {"   ", ""}, {strings.Repeat("ก", MaxMessageRunes+1), ""}, {"hi", "rm -rf"}, {"\xff\xfe", ""},
	} {
		if _, err := svc.Ask(context.Background(), 7, bad.msg, bad.action); !errors.Is(err, ErrValidation) {
			t.Errorf("Ask(%q, %q) err = %v, want validation", bad.msg[:min(len(bad.msg), 10)], bad.action, err)
		}
	}
	if _, err := svc.Ask(context.Background(), 7, strings.Repeat("ก", MaxMessageRunes), ""); err != nil {
		t.Errorf("1000 Thai characters refused: %v", err)
	}
	for _, step := range []string{"SearchLessons", "SaveExchange"} {
		store := &fakeStore{fail: step}
		if _, err := NewService(store).Ask(context.Background(), 7, "sql", ""); err == nil {
			t.Errorf("failure in %s not reported", step)
		}
	}
}

type tokenAsUser struct{}

func (tokenAsUser) Verify(token string) (int64, string, error) {
	if token == "user-7" {
		return 7, "learner", nil
	}
	return 0, "", errors.New("bad token")
}

func TestTutorHandler(t *testing.T) {
	store := &fakeStore{matches: []LessonMatch{{CourseTitle: "SQL", Lesson: "Joins", LessonType: "video", Enrolled: true}}}
	mux := http.NewServeMux()
	NewHandler(NewService(store)).RegisterRoutes(mux, platform.RequireAuth(tokenAsUser{}))
	post := func(token, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest("POST", "/api/v1/ai/tutor", strings.NewReader(body))
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec
	}
	if rec := post("", `{"message":"hi"}`); rec.Code != http.StatusUnauthorized {
		t.Fatalf("no token = %d", rec.Code)
	}
	rec := post("user-7", `{"message":"SQL join คืออะไร"}`)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"conversation_id":9`) || !strings.Contains(rec.Body.String(), "Joins") {
		t.Fatalf("ask = %d %s", rec.Code, rec.Body)
	}
	if strings.Join(store.terms, ",") != "sql,join" {
		t.Fatalf("terms = %v", store.terms)
	}
	for _, body := range []string{`{"message":""}`, `{"message":"hi","action":"nope"}`, `{"message":`} {
		if rec := post("user-7", body); rec.Code != http.StatusBadRequest {
			t.Errorf("%s = %d, want 400", body, rec.Code)
		}
	}
	if rec := post("user-7", `{"message":""}`); strings.Contains(rec.Body.String(), "validation failed") {
		t.Errorf("internal error text leaked: %s", rec.Body)
	}
	store.fail = "SaveExchange"
	if rec := post("user-7", `{"message":"sql"}`); rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), "db down") {
		t.Fatalf("store failure = %d %s", rec.Code, rec.Body)
	}
}

func TestTutorRateLimit(t *testing.T) {
	mux := http.NewServeMux()
	NewHandler(NewService(&fakeStore{})).RegisterRoutes(mux, platform.RequireAuth(tokenAsUser{}))
	limited := 0
	for i := 0; i < MessagesPerMinute+5; i++ {
		req := httptest.NewRequest("POST", "/api/v1/ai/tutor", strings.NewReader(`{"message":"hi"}`))
		req.Header.Set("Authorization", "Bearer user-7")
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code == http.StatusTooManyRequests {
			limited++
		}
	}
	if limited != 5 {
		t.Fatalf("limited %d of %d requests, want 5", limited, MessagesPerMinute+5)
	}
}
