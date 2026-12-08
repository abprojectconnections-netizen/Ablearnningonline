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

// Thai course names are printed with the embedded font (Sarabun-based) (the PDF
// used to replace them with '?').
func TestCertificatePDFPrintsThai(t *testing.T) {
	doc, err := renderCertificate(Record{ID: 5, CertificateCode: "ABL-5",
		CourseName: "การวิเคราะห์ข้อมูลด้วย SQL ที่ใช้ได้จริง", IssuedAt: "2026-12-08T17:30:00Z"})
	if err != nil {
		t.Fatal(err)
	}
	var buf bytes.Buffer
	if err := doc.Output(&buf); err != nil {
		t.Fatal(err)
	}
	pdf := buf.String()
	if !strings.Contains(pdf, "/BaseFont /utf8certsans") || !strings.Contains(pdf, "FontFile2") {
		t.Fatal("certificate font not embedded")
	}
	if strings.Contains(pdf, "?????") {
		t.Fatal("Thai replaced with question marks")
	}
}

func TestIssuedDates(t *testing.T) {
	// 17:30 UTC on 8 Dec is already 9 Dec in Thailand.
	th, en := issuedDates("2026-12-08T17:30:00Z")
	if th != "9 ธันวาคม 2569" || en != "9 December 2026" {
		t.Fatalf("dates = %q / %q", th, en)
	}
	if th, en := issuedDates("not a date"); th != "not a date" || en != "not a date" {
		t.Fatalf("bad input = %q / %q", th, en)
	}
}

func TestRaiseThaiTones(t *testing.T) {
	cases := map[string]string{
		"ที่":     "ท\u0e35\uf713", // mai ek after sara ii
		"เริ่ม":   "เร\u0e34\uf713ม",
		"น้ำ":     "น\uf714\u0e33", // mai tho before sara am
		"ก่อน":    "ก่อน",          // tone on a bare consonant stays
		"SQL 101": "SQL 101",
		"":        "",
	}
	for in, want := range cases {
		if got := raiseThaiTones(in); got != want {
			t.Errorf("raiseThaiTones(%q) = %+q, want %+q", in, got, want)
		}
	}
}
