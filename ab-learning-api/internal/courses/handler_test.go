package courses

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/DATA-DOG/go-sqlmock"
)

func newCoursesServer(t *testing.T) (http.Handler, sqlmock.Sqlmock) {
	t.Helper()
	db, mock, err := sqlmock.New()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	mux := http.NewServeMux()
	Register(mux, NewService(NewRepository(db)))
	return mux, mock
}

func fetch(h http.Handler, path string) *httptest.ResponseRecorder {
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest("GET", path, nil))
	return rec
}

func TestCoursesBadIDs(t *testing.T) {
	h, _ := newCoursesServer(t)
	for _, p := range []string{"/api/v1/courses/abc", "/api/v1/courses/0", "/api/v1/courses/abc/curriculum"} {
		if rec := fetch(h, p); rec.Code != http.StatusBadRequest {
			t.Errorf("GET %s = %d, want 400", p, rec.Code)
		}
	}
}

// Unpublished or missing courses are 404 for the course and its
// curriculum, without querying the curriculum.
func TestCoursesNotFound(t *testing.T) {
	for _, p := range []string{"/api/v1/courses/9", "/api/v1/courses/9/curriculum"} {
		h, mock := newCoursesServer(t)
		mock.ExpectQuery("c.status = 'published'").WithArgs(int64(9)).WillReturnRows(sqlmock.NewRows([]string{"id"}))
		if rec := fetch(h, p); rec.Code != http.StatusNotFound {
			t.Errorf("GET %s = %d, want 404", p, rec.Code)
		}
		if err := mock.ExpectationsWereMet(); err != nil {
			t.Errorf("GET %s: %v", p, err)
		}
	}
}

// Database failures answer 500 without leaking the error text.
func TestCoursesDatabaseErrors(t *testing.T) {
	for _, p := range []string{
		"/api/v1/courses", "/api/v1/search?q=go", "/api/v1/categories",
		"/api/v1/courses/9", "/api/v1/courses/9/curriculum",
	} {
		h, mock := newCoursesServer(t)
		mock.ExpectQuery(".").WillReturnError(errors.New("secret dsn detail"))
		rec := fetch(h, p)
		if rec.Code != http.StatusInternalServerError {
			t.Errorf("GET %s = %d, want 500", p, rec.Code)
		}
		if strings.Contains(rec.Body.String(), "secret") {
			t.Errorf("GET %s leaks the error: %s", p, rec.Body)
		}
	}
}

func TestCategoriesList(t *testing.T) {
	h, mock := newCoursesServer(t)
	mock.ExpectQuery("FROM categories").WillReturnRows(sqlmock.NewRows([]string{"id", "name_th", "name_en", "slug"}).
		AddRow(1, "การเขียนโปรแกรม", "Programming", "programming"))
	rec := fetch(h, "/api/v1/categories")
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"programming"`) {
		t.Fatalf("= %d %s", rec.Code, rec.Body)
	}
}

func TestSearchTrimsQueryAndClampsPaging(t *testing.T) {
	h, mock := newCoursesServer(t)
	// limit=500 is clamped to 100 and page=0 to 1 (offset 0); the query
	// is trimmed before it reaches LIKE.
	mock.ExpectQuery("LIKE").WithArgs("%go%", "%go%", 100, 0).WillReturnRows(sqlmock.NewRows([]string{"id"}))
	rec := fetch(h, "/api/v1/search?q=%20go%20&limit=500&page=0")
	if rec.Code != http.StatusOK {
		t.Fatalf("= %d %s", rec.Code, rec.Body)
	}
	if err := mock.ExpectationsWereMet(); err != nil {
		t.Fatal(err)
	}
}
