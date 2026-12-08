package home

import (
	"database/sql"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/DATA-DOG/go-sqlmock"
	"github.com/ablearning/api/internal/platform"
)

type tokenAsUser struct{}

func (tokenAsUser) Verify(token string) (int64, string, error) {
	if token == "user-7" {
		return 7, "learner", nil
	}
	return 0, "", errors.New("bad token")
}

func newHomeServer(t *testing.T) (http.Handler, sqlmock.Sqlmock) {
	t.Helper()
	db, mock, err := sqlmock.New()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	mux := http.NewServeMux()
	NewHandler(NewService(NewRepository(db))).RegisterRoutes(mux, platform.RequireAuth(tokenAsUser{}))
	return mux, mock
}

func getHome(h http.Handler, token string) *httptest.ResponseRecorder {
	req := httptest.NewRequest("GET", "/api/v1/home", nil)
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

func TestHomeRequiresToken(t *testing.T) {
	h, _ := newHomeServer(t)
	if rec := getHome(h, ""); rec.Code != http.StatusUnauthorized {
		t.Fatalf("= %d, want 401", rec.Code)
	}
}

func TestHomeFeedFromDatabase(t *testing.T) {
	h, mock := newHomeServer(t)
	mock.ExpectQuery("FROM profiles").WithArgs(int64(7)).
		WillReturnRows(sqlmock.NewRows([]string{"name"}).AddRow("Ploy"))
	mock.ExpectQuery("e.status = 'in_progress'").WithArgs(int64(7), 5).
		WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "progress"}).AddRow(1, "Go Backend", "Ann", 40.0))
	mock.ExpectQuery("published").
		WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "price", "discount", "rating"}).
			AddRow(2, "SQL", "Ben", 990.0, nil, 4.5))
	mock.ExpectQuery("FROM live_sessions").WithArgs(3).
		WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "scheduled_at", "status"}).
			AddRow(3, "Office hours", "Ann", time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC), "upcoming"))
	mock.ExpectQuery("AVG\\(progress_pct\\)").WithArgs(int64(7)).
		WillReturnRows(sqlmock.NewRows([]string{"avg"}).AddRow(40.0))

	rec := getHome(h, "user-7")
	if rec.Code != http.StatusOK {
		t.Fatalf("= %d %s", rec.Code, rec.Body)
	}
	for _, want := range []string{`"Ploy"`, `"Go Backend"`, `"SQL"`, `"Office hours"`, `2026-12-10T12:00:00Z`} {
		if !strings.Contains(rec.Body.String(), want) {
			t.Errorf("feed lacks %s: %s", want, rec.Body)
		}
	}
	if err := mock.ExpectationsWereMet(); err != nil {
		t.Fatal(err)
	}
}

// A new learner (no profile, no enrollments, nothing live) gets the
// default greeting and empty arrays, never null, which the app relies on.
func TestHomeFeedForNewLearner(t *testing.T) {
	h, mock := newHomeServer(t)
	mock.ExpectQuery("FROM profiles").WillReturnError(sql.ErrNoRows)
	mock.ExpectQuery("in_progress").WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "progress"}))
	mock.ExpectQuery("published").WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "price", "discount", "rating"}))
	mock.ExpectQuery("FROM live_sessions").WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "scheduled_at", "status"}))
	mock.ExpectQuery("AVG").WillReturnRows(sqlmock.NewRows([]string{"avg"}).AddRow(nil))

	rec := getHome(h, "user-7")
	if rec.Code != http.StatusOK {
		t.Fatalf("= %d %s", rec.Code, rec.Body)
	}
	body := rec.Body.String()
	if strings.Contains(body, "null") {
		t.Fatalf("empty feed contains null: %s", body)
	}
	if !strings.Contains(body, "นักเรียน") {
		t.Fatalf("default greeting missing: %s", body)
	}
}

// Whichever query fails, the learner gets a 500 with no internals leaked.
func TestHomeFeedDatabaseErrors(t *testing.T) {
	steps := []func(m sqlmock.Sqlmock){
		func(m sqlmock.Sqlmock) {
			m.ExpectQuery("FROM profiles").WillReturnRows(sqlmock.NewRows([]string{"name"}).AddRow("Ploy"))
		},
		func(m sqlmock.Sqlmock) {
			m.ExpectQuery("in_progress").WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "progress"}))
		},
		func(m sqlmock.Sqlmock) {
			m.ExpectQuery("published").WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "price", "discount", "rating"}))
		},
		func(m sqlmock.Sqlmock) {
			m.ExpectQuery("FROM live_sessions").WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "scheduled_at", "status"}))
		},
		func(m sqlmock.Sqlmock) {
			m.ExpectQuery("AVG").WillReturnRows(sqlmock.NewRows([]string{"avg"}).AddRow(1.0))
		},
	}
	for failAt := range steps {
		h, mock := newHomeServer(t)
		for i := 0; i < failAt; i++ {
			steps[i](mock)
		}
		mock.ExpectQuery(".").WillReturnError(errors.New("secret dsn detail"))
		rec := getHome(h, "user-7")
		if rec.Code != http.StatusInternalServerError {
			t.Errorf("failure at query %d: = %d, want 500", failAt+1, rec.Code)
		}
		if strings.Contains(rec.Body.String(), "secret dsn detail") {
			t.Errorf("failure at query %d leaks the error: %s", failAt+1, rec.Body)
		}
	}
}

// A row that does not scan is reported as an error, not a half feed.
func TestHomeFeedScanErrors(t *testing.T) {
	h, mock := newHomeServer(t)
	mock.ExpectQuery("FROM profiles").WillReturnRows(sqlmock.NewRows([]string{"name"}).AddRow("Ploy"))
	mock.ExpectQuery("in_progress").WillReturnRows(sqlmock.NewRows([]string{"id", "title", "instructor", "progress"}).
		AddRow("not-a-number", "x", "y", "z"))
	if rec := getHome(h, "user-7"); rec.Code != http.StatusInternalServerError {
		t.Fatalf("= %d, want 500", rec.Code)
	}
}
