package quiz

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

type tokenAsUser struct{}

func (tokenAsUser) Verify(token string) (int64, string, error) {
	if token == "user-7" {
		return 7, "learner", nil
	}
	return 0, "", errors.New("bad token")
}

func newQuizServer(t *testing.T, enrolled bool) (http.Handler, *fakeCompleter) {
	t.Helper()
	store := newFakeStore()
	quiz, questions := twoQuestionQuiz()
	quiz.LessonID = ptrInt64(55)
	store.addQuiz(quiz, questions...)
	completer := &fakeCompleter{}
	svc := NewService(store, fakeEnrollments{enrolled: enrolled}).WithLessonCompleter(completer)
	mux := http.NewServeMux()
	NewHandler(svc).RegisterRoutes(mux, platform.RequireAuth(tokenAsUser{}))
	return mux, completer
}

func do(t *testing.T, h http.Handler, method, path, token, body string) (int, string) {
	t.Helper()
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec.Code, rec.Body.String()
}

func TestQuizHandlersRequireToken(t *testing.T) {
	h, _ := newQuizServer(t, true)
	for _, rt := range [][2]string{
		{"GET", "/api/v1/quizzes/1"},
		{"POST", "/api/v1/quizzes/1/submit"},
		{"GET", "/api/v1/quizzes/1/attempts"},
		{"GET", "/api/v1/courses/10/quiz"},
		{"GET", "/api/v1/lessons/55/quiz"},
	} {
		if code, _ := do(t, h, rt[0], rt[1], "", "{}"); code != http.StatusUnauthorized {
			t.Errorf("%s %s = %d, want 401", rt[0], rt[1], code)
		}
	}
}

func TestQuizReadHandlers(t *testing.T) {
	h, _ := newQuizServer(t, true)
	cases := []struct {
		path string
		want int
	}{
		{"/api/v1/quizzes/1", http.StatusOK},
		{"/api/v1/quizzes/2", http.StatusNotFound},
		{"/api/v1/quizzes/x", http.StatusBadRequest},
		{"/api/v1/courses/10/quiz", http.StatusOK},
		{"/api/v1/courses/11/quiz", http.StatusNotFound},
		{"/api/v1/courses/x/quiz", http.StatusBadRequest},
		{"/api/v1/lessons/55/quiz", http.StatusOK},
		{"/api/v1/lessons/56/quiz", http.StatusNotFound},
		{"/api/v1/lessons/x/quiz", http.StatusBadRequest},
		{"/api/v1/quizzes/1/attempts", http.StatusOK},
		{"/api/v1/quizzes/2/attempts", http.StatusNotFound},
		{"/api/v1/quizzes/x/attempts", http.StatusBadRequest},
	}
	for _, c := range cases {
		code, body := do(t, h, "GET", c.path, "user-7", "")
		if code != c.want {
			t.Errorf("GET %s = %d %s, want %d", c.path, code, body, c.want)
		}
		if code == http.StatusOK && strings.Contains(body, "correct_choice") {
			t.Errorf("GET %s leaks correct answers: %s", c.path, body)
		}
	}
}

func TestSubmitHandlerGradesAndCompletesLesson(t *testing.T) {
	h, completer := newQuizServer(t, true)
	code, body := do(t, h, "POST", "/api/v1/quizzes/1/submit", "user-7", `{"answers":{"100":"a","101":"b"}}`)
	if code != http.StatusOK {
		t.Fatalf("submit = %d %s", code, body)
	}
	var res map[string]any
	if err := json.Unmarshal([]byte(body), &res); err != nil {
		t.Fatal(err)
	}
	if res["passed"] != true {
		t.Fatalf("all-correct attempt not passed: %s", body)
	}
	if len(completer.calls) != 1 {
		t.Fatalf("lesson completions = %v, want one", completer.calls)
	}
	code, body = do(t, h, "GET", "/api/v1/quizzes/1/attempts", "user-7", "")
	if code != http.StatusOK || !strings.Contains(body, "100") {
		t.Fatalf("history after submit = %d %s", code, body)
	}
}

func TestSubmitHandlerRejectsBadRequests(t *testing.T) {
	h, _ := newQuizServer(t, true)
	notEnrolled, _ := newQuizServer(t, false)
	cases := []struct {
		name   string
		h      http.Handler
		path   string
		body   string
		status int
	}{
		{"malformed body", h, "/api/v1/quizzes/1/submit", `{"answers":`, http.StatusBadRequest},
		{"bad id", h, "/api/v1/quizzes/x/submit", `{"answers":{"100":"a"}}`, http.StatusBadRequest},
		{"no answers", h, "/api/v1/quizzes/1/submit", `{"answers":{}}`, http.StatusBadRequest},
		{"unknown quiz", h, "/api/v1/quizzes/2/submit", `{"answers":{"100":"a"}}`, http.StatusNotFound},
		{"not enrolled", notEnrolled, "/api/v1/quizzes/1/submit", `{"answers":{"100":"a"}}`, http.StatusForbidden},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if code, body := do(t, c.h, "POST", c.path, "user-7", c.body); code != c.status {
				t.Fatalf("status = %d %s, want %d", code, body, c.status)
			}
		})
	}
}

func ptrInt64(v int64) *int64 { return &v }
