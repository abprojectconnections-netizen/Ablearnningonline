package certificate

import (
	"bytes"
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

func newCertServer(t *testing.T) (http.Handler, sqlmock.Sqlmock) {
	t.Helper()
	db, mock, err := sqlmock.New()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	mux := http.NewServeMux()
	NewHTTPHandler(NewSQLRepository(db)).RegisterRoutes(mux, platform.RequireAuth(tokenAsUser{}))
	return mux, mock
}

func get(t *testing.T, h http.Handler, path, token string) *httptest.ResponseRecorder {
	t.Helper()
	req := httptest.NewRequest("GET", path, nil)
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	return rec
}

var certColumns = []string{"id", "certificate_code", "title", "issued_at"}

func TestCertificateRoutesRequireToken(t *testing.T) {
	h, _ := newCertServer(t)
	for _, p := range []string{"/api/v1/certificates", "/api/v1/certificates/1/download"} {
		if rec := get(t, h, p, ""); rec.Code != http.StatusUnauthorized {
			t.Errorf("GET %s = %d, want 401", p, rec.Code)
		}
	}
}

func TestListCertificatesForCaller(t *testing.T) {
	h, mock := newCertServer(t)
	issued := time.Date(2026, 12, 1, 9, 0, 0, 0, time.UTC)
	mock.ExpectQuery("FROM certificates").WithArgs(int64(7)).
		WillReturnRows(sqlmock.NewRows(certColumns).AddRow(3, "ABL-3", "Go Backend Essentials", issued))
	rec := get(t, h, "/api/v1/certificates", "user-7")
	if rec.Code != http.StatusOK {
		t.Fatalf("list = %d %s", rec.Code, rec.Body)
	}
	for _, want := range []string{`"certificate_code":"ABL-3"`, `"pdf_url":"/api/v1/certificates/3/download"`, `"issued_at":"2026-12-01T09:00:00Z"`} {
		if !strings.Contains(rec.Body.String(), want) {
			t.Errorf("body %s lacks %s", rec.Body, want)
		}
	}
	if err := mock.ExpectationsWereMet(); err != nil {
		t.Fatal(err)
	}
}

func TestListCertificatesDatabaseError(t *testing.T) {
	h, mock := newCertServer(t)
	mock.ExpectQuery("FROM certificates").WillReturnError(errors.New("db down"))
	if rec := get(t, h, "/api/v1/certificates", "user-7"); rec.Code != http.StatusInternalServerError {
		t.Fatalf("list on db error = %d, want 500", rec.Code)
	}
}

func TestDownloadCertificatePDF(t *testing.T) {
	h, mock := newCertServer(t)
	mock.ExpectQuery("WHERE e.user_id = \\? AND c.id = \\?").WithArgs(int64(7), int64(3)).
		WillReturnRows(sqlmock.NewRows(certColumns).AddRow(3, "ABL-3", "Go Backend Essentials", time.Now()))
	rec := get(t, h, "/api/v1/certificates/3/download", "user-7")
	if rec.Code != http.StatusOK {
		t.Fatalf("download = %d %s", rec.Code, rec.Body)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/pdf" {
		t.Fatalf("Content-Type = %q", ct)
	}
	if !bytes.HasPrefix(rec.Body.Bytes(), []byte("%PDF")) {
		t.Fatal("body is not a PDF")
	}
	if cd := rec.Header().Get("Content-Disposition"); !strings.Contains(cd, "certificate-3.pdf") {
		t.Fatalf("Content-Disposition = %q", cd)
	}
}

func TestDownloadCertificateErrors(t *testing.T) {
	t.Run("bad id", func(t *testing.T) {
		h, _ := newCertServer(t)
		for _, id := range []string{"x", "0", "-1"} {
			if rec := get(t, h, "/api/v1/certificates/"+id+"/download", "user-7"); rec.Code != http.StatusBadRequest {
				t.Errorf("id %q = %d, want 400", id, rec.Code)
			}
		}
	})
	t.Run("someone else's or missing", func(t *testing.T) {
		h, mock := newCertServer(t)
		mock.ExpectQuery("FROM certificates").WithArgs(int64(7), int64(9)).
			WillReturnRows(sqlmock.NewRows(certColumns))
		if rec := get(t, h, "/api/v1/certificates/9/download", "user-7"); rec.Code != http.StatusNotFound {
			t.Fatalf("= %d, want 404", rec.Code)
		}
	})
	t.Run("database error", func(t *testing.T) {
		h, mock := newCertServer(t)
		mock.ExpectQuery("FROM certificates").WillReturnError(errors.New("db down"))
		if rec := get(t, h, "/api/v1/certificates/9/download", "user-7"); rec.Code != http.StatusInternalServerError {
			t.Fatalf("= %d, want 500", rec.Code)
		}
	})
}

// Course names outside ASCII (Thai) are replaced, because the built-in PDF
// font has no Thai glyphs. Pinned here so the limitation stays visible.
func TestPrintableASCII(t *testing.T) {
	if got := printableASCII("Go 101"); got != "Go 101" {
		t.Fatalf("ascii changed: %q", got)
	}
	if got := printableASCII("คอร์ส Go\n"); got != "????? Go?" {
		t.Fatalf("got %q", got)
	}
}
