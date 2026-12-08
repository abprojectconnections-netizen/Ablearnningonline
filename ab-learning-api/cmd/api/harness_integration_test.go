package main

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"testing"
	"time"

	"github.com/ablearning/api/internal/config"
	"github.com/ablearning/api/internal/database"
	"github.com/ablearning/api/internal/security"
)

const harnessSecret = "harness-test-secret-0123456789abcd"

// apiHarness drives the full server handler against the CI MySQL database.
type apiHarness struct {
	t       *testing.T
	db      *sql.DB
	handler http.Handler
}

func newHarness(t *testing.T) *apiHarness {
	t.Helper()
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping API journey")
	}
	if err := database.Migrate(dsn, "../../db/migrations"); err != nil {
		t.Fatalf("migrate: %v", err)
	}
	db, err := database.Open(dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	if err := database.SeedDev(db); err != nil {
		t.Fatalf("seed: %v", err)
	}
	if err := database.SeedDevQuizzes(db); err != nil {
		t.Fatalf("seed quizzes: %v", err)
	}
	h := newHandler(config.Config{
		Env: "test", JWTSecret: harnessSecret, UploadDir: t.TempDir(), MaxVideoMB: 10,
		RateLimitRequests: 1_000_000, RateLimitWindowSec: 60,
		PaymentMode: "sandbox", PaymentProvider: "sandbox", PaymentWebhookSecret: "harness-webhook-secret",
		CORSAllowOrigin: "http://localhost",
		AuthDelivery:    "log", // dev delivery: codes and reset tokens go to the log
	}, db)
	return &apiHarness{t: t, db: db, handler: h}
}

// newHandler is buildHandler for tests whose configuration is known good.
func newHandler(cfg config.Config, db *sql.DB) http.Handler {
	h, err := buildHandler(cfg, db)
	if err != nil {
		panic(err)
	}
	return h
}

// tokenFor signs an access token for a seeded user.
func (a *apiHarness) tokenFor(email, role string) string {
	a.t.Helper()
	var id int64
	if err := a.db.QueryRow(`SELECT id FROM users WHERE email = ?`, email).Scan(&id); err != nil {
		a.t.Fatalf("user %s: %v", email, err)
	}
	tok, err := security.IssueToken(harnessSecret, id, role, "access", time.Hour)
	if err != nil {
		a.t.Fatal(err)
	}
	return tok
}

// raw sends a request with a ready-made body and content type.
func (a *apiHarness) raw(method, path, token, contentType string, body io.Reader) (int, []byte) {
	req := httptest.NewRequest(method, path, body)
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	rec := httptest.NewRecorder()
	a.handler.ServeHTTP(rec, req)
	return rec.Code, rec.Body.Bytes()
}

// call sends JSON and returns the status and body.
func (a *apiHarness) call(method, path, token string, body any) (int, []byte) {
	var r io.Reader
	if body != nil {
		b, _ := json.Marshal(body)
		r = bytes.NewReader(b)
	}
	return a.raw(method, path, token, "application/json", r)
}

// must fails the test unless the status matches; out (optional) is decoded.
func (a *apiHarness) must(want int, method, path, token string, body, out any) {
	a.t.Helper()
	got, raw := a.call(method, path, token, body)
	if got != want {
		a.t.Fatalf("%s %s: status %d, want %d: %s", method, path, got, want, raw)
	}
	if out != nil {
		if err := json.Unmarshal(raw, out); err != nil {
			a.t.Fatalf("%s %s: decode: %v: %s", method, path, err, raw)
		}
	}
}

func jsonInto(raw []byte, out any) error { return json.Unmarshal(raw, out) }

func urlQuery(s string) string { return url.QueryEscape(s) }

// ok fails the test unless the request succeeds (any 2xx).
func (a *apiHarness) ok(method, path, token string, body any) {
	a.t.Helper()
	got, raw := a.call(method, path, token, body)
	if got < 200 || got > 299 {
		a.t.Fatalf("%s %s: status %d: %s", method, path, got, raw)
	}
}
