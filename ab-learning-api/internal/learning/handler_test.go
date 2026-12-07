package learning

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

// tokenAsUser verifies "user-<n>" tokens as user n, so handler tests run
// through the real RequireAuth middleware.
type tokenAsUser struct{}

func (tokenAsUser) Verify(token string) (int64, string, error) {
	switch token {
	case "user-7":
		return 7, "learner", nil
	case "user-8":
		return 8, "learner", nil
	}
	return 0, "", errors.New("bad token")
}

func newLearningServer(t *testing.T, store *fakeStore, paid bool) http.Handler {
	t.Helper()
	mux := http.NewServeMux()
	svc := NewService(store, fakePurchases{paid: paid}, &fakeCertificates{})
	NewHandler(svc).RegisterRoutes(mux, platform.RequireAuth(tokenAsUser{}))
	return mux
}

func call(t *testing.T, h http.Handler, method, path, token, body string) (int, map[string]any) {
	t.Helper()
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	var out map[string]any
	_ = json.Unmarshal(rec.Body.Bytes(), &out)
	return rec.Code, out
}

func TestLearningHandlersRequireToken(t *testing.T) {
	h := newLearningServer(t, newFakeStore(), false)
	for _, rt := range [][2]string{
		{"GET", "/api/v1/me/courses"},
		{"POST", "/api/v1/enrollments"},
		{"GET", "/api/v1/enrollments/1"},
		{"GET", "/api/v1/lessons/1"},
		{"POST", "/api/v1/lessons/1/progress"},
	} {
		if code, _ := call(t, h, rt[0], rt[1], "", "{}"); code != http.StatusUnauthorized {
			t.Errorf("%s %s without token = %d, want 401", rt[0], rt[1], code)
		}
		if code, _ := call(t, h, rt[0], rt[1], "forged", "{}"); code != http.StatusUnauthorized {
			t.Errorf("%s %s with forged token = %d, want 401", rt[0], rt[1], code)
		}
	}
}

func TestEnrollHandlerCreatesThenReturnsExisting(t *testing.T) {
	store := newFakeStore()
	store.addCourse(1, "published", 0, nil)
	h := newLearningServer(t, store, false)

	code, body := call(t, h, "POST", "/api/v1/enrollments", "user-7", `{"course_id":1}`)
	if code != http.StatusCreated {
		t.Fatalf("first enroll = %d %v, want 201", code, body)
	}
	if code, _ := call(t, h, "POST", "/api/v1/enrollments", "user-7", `{"course_id":1}`); code != http.StatusOK {
		t.Fatalf("repeat enroll = %d, want 200", code)
	}
	code, list := call(t, h, "GET", "/api/v1/me/courses", "user-7", "")
	if code != http.StatusOK {
		t.Fatalf("my courses = %d %v", code, list)
	}
}

func TestEnrollHandlerRejectsBadInput(t *testing.T) {
	store := newFakeStore()
	store.addCourse(1, "published", 990, nil)
	h := newLearningServer(t, store, false)

	cases := []struct {
		name, body string
		want       int
	}{
		{"malformed body", `{"course_id":`, http.StatusBadRequest},
		{"enrolling somebody else", `{"course_id":1,"user_id":8}`, http.StatusForbidden},
		{"paid course not bought", `{"course_id":1}`, http.StatusPaymentRequired},
		{"unknown course", `{"course_id":404}`, http.StatusNotFound},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if code, body := call(t, h, "POST", "/api/v1/enrollments", "user-7", c.body); code != c.want {
				t.Fatalf("status = %d %v, want %d", code, body, c.want)
			}
		})
	}
}

func TestGetEnrollmentHandlerScopesToCaller(t *testing.T) {
	store := newFakeStore()
	store.addCourse(1, "published", 0, nil)
	h := newLearningServer(t, store, false)
	_, created := call(t, h, "POST", "/api/v1/enrollments", "user-7", `{"course_id":1}`)
	id := int64(created["id"].(float64))
	path := "/api/v1/enrollments/" + strconv.FormatInt(id, 10)

	if code, _ := call(t, h, "GET", path, "user-7", ""); code != http.StatusOK {
		t.Fatalf("owner read = %d, want 200", code)
	}
	if code, _ := call(t, h, "GET", path, "user-8", ""); code != http.StatusNotFound {
		t.Fatalf("other learner read = %d, want 404", code)
	}
	if code, _ := call(t, h, "GET", "/api/v1/enrollments/abc", "user-7", ""); code != http.StatusBadRequest {
		t.Fatalf("bad id = %d, want 400", code)
	}
}

func TestLessonHandlersPreviewAndProgress(t *testing.T) {
	store := newFakeStore()
	store.addCourse(1, "published", 0, nil)
	store.addLesson(1, 11, true)
	store.addLesson(1, 12, false)
	h := newLearningServer(t, store, false)

	if code, _ := call(t, h, "GET", "/api/v1/lessons/11", "user-7", ""); code != http.StatusOK {
		t.Fatalf("preview lesson = %d, want 200", code)
	}
	if code, _ := call(t, h, "GET", "/api/v1/lessons/12", "user-7", ""); code != http.StatusForbidden {
		t.Fatalf("locked lesson before enrolling = %d, want 403", code)
	}
	if code, _ := call(t, h, "GET", "/api/v1/lessons/x", "user-7", ""); code != http.StatusBadRequest {
		t.Fatalf("bad lesson id = %d, want 400", code)
	}

	call(t, h, "POST", "/api/v1/enrollments", "user-7", `{"course_id":1}`)
	if code, body := call(t, h, "GET", "/api/v1/lessons/12", "user-7", ""); code != http.StatusOK {
		t.Fatalf("lesson after enrolling = %d %v", code, body)
	}
	if code, _ := call(t, h, "POST", "/api/v1/lessons/12/progress", "user-7", `{"watched_seconds":`); code != http.StatusBadRequest {
		t.Fatalf("malformed progress = %d, want 400", code)
	}
	if code, _ := call(t, h, "POST", "/api/v1/lessons/x/progress", "user-7", `{}`); code != http.StatusBadRequest {
		t.Fatalf("bad id progress = %d, want 400", code)
	}
	code, body := call(t, h, "POST", "/api/v1/lessons/12/progress", "user-7", `{"watched_seconds":30,"status":"completed"}`)
	if code != http.StatusOK {
		t.Fatalf("save progress = %d %v, want 200", code, body)
	}
	if code, _ := call(t, h, "POST", "/api/v1/lessons/12/progress", "user-8", `{"watched_seconds":30}`); code == http.StatusOK {
		t.Fatal("a learner without the course saved progress")
	}
}

func TestCompleteQuizLessonFinishesCourseAndIssuesCertificate(t *testing.T) {
	store := newFakeStore()
	store.addCourse(1, "published", 0, nil)
	store.addLesson(1, 21, false)
	store.lessons[21] = Lesson{ID: 21, CourseID: 1, Type: "quiz", HasQuiz: true}
	certs := &fakeCertificates{}
	svc := NewService(store, fakePurchases{}, certs)
	ctx := context.Background()

	if err := svc.CompleteQuizLesson(ctx, 7, 21); !errors.Is(err, ErrEnrollmentNotFound) {
		t.Fatalf("without enrollment err = %v, want ErrEnrollmentNotFound", err)
	}
	if _, _, err := svc.Enroll(ctx, 7, 1); err != nil {
		t.Fatal(err)
	}
	if err := svc.CompleteQuizLesson(ctx, 7, 21); err != nil {
		t.Fatal(err)
	}
	e, err := store.FindEnrollmentByUserAndCourse(ctx, 7, 1)
	if err != nil {
		t.Fatal(err)
	}
	if e.Status != StatusCompleted {
		t.Fatalf("status = %q, want completed", e.Status)
	}
	if len(certs.issued) != 1 {
		t.Fatalf("certificates issued = %d, want 1", len(certs.issued))
	}
	if err := svc.CompleteQuizLesson(ctx, 7, 999); err == nil {
		t.Fatal("unknown lesson accepted")
	}
}

func TestIsEnrolled(t *testing.T) {
	store := newFakeStore()
	store.addCourse(1, "published", 0, nil)
	svc := NewService(store, fakePurchases{}, nil)
	ctx := context.Background()
	if ok, err := svc.IsEnrolled(ctx, 7, 1); err != nil || ok {
		t.Fatalf("before = %v, %v; want false, nil", ok, err)
	}
	if _, _, err := svc.Enroll(ctx, 7, 1); err != nil {
		t.Fatal(err)
	}
	if ok, err := svc.IsEnrolled(ctx, 7, 1); err != nil || !ok {
		t.Fatalf("after = %v, %v; want true, nil", ok, err)
	}
}
