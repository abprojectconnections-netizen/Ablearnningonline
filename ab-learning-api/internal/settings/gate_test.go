package settings

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

type failingStore struct{ memStore }

func (failingStore) Load(context.Context) (map[string]Stored, error) {
	return nil, errors.New("db down")
}

func gateFor(t *testing.T, svc *Service) func(method, path, token string) *httptest.ResponseRecorder {
	t.Helper()
	ok := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) })
	h := Gate(svc, fakeVerifier{})(ok)
	return func(method, path, token string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, nil)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec
	}
}

func TestGateMaintenanceMode(t *testing.T) {
	ctx := context.Background()
	svc := NewService(newMem())
	do := gateFor(t, svc)

	if got := do("GET", "/api/v1/courses", "").Code; got != http.StatusNoContent {
		t.Fatalf("maintenance off: got %d", got)
	}
	if _, err := svc.Update(ctx, 1, map[string]any{"maintenance_mode": true}); err != nil {
		t.Fatal(err)
	}
	rec := do("GET", "/api/v1/courses", "learner")
	if rec.Code != http.StatusServiceUnavailable || rec.Header().Get("Retry-After") == "" {
		t.Fatalf("learner during maintenance: got %d", rec.Code)
	}
	for _, c := range []struct{ method, path, token string }{
		{"GET", "/api/v1/courses", "admin"},
		{"POST", "/api/v1/auth/login", ""},
		{"GET", "/api/v1/health", ""},
		{"GET", "/api/v1/settings/public", ""},
		{"POST", "/api/v1/payments/webhook/sandbox", ""},
		{"PUT", "/api/v1/admin/settings", "learner"}, // role check happens later
		{"OPTIONS", "/api/v1/courses", ""},
		{"GET", "/uploads/images/a.png", ""},
	} {
		if got := do(c.method, c.path, c.token).Code; got != http.StatusNoContent {
			t.Errorf("%s %s (%s): got %d, want open", c.method, c.path, c.token, got)
		}
	}
	if got := do("GET", "/api/v1/administrator", "").Code; got != http.StatusServiceUnavailable {
		t.Errorf("prefix must match whole segments: got %d", got)
	}
}

func TestGateRegistrationSwitch(t *testing.T) {
	svc := NewService(newMem())
	do := gateFor(t, svc)
	if got := do("POST", "/api/v1/auth/register", "").Code; got != http.StatusNoContent {
		t.Fatalf("open by default: got %d", got)
	}
	if _, err := svc.Update(context.Background(), 1, map[string]any{"allow_registration": false}); err != nil {
		t.Fatal(err)
	}
	if got := do("POST", "/api/v1/auth/register", "").Code; got != http.StatusForbidden {
		t.Fatalf("closed: got %d", got)
	}
	if got := do("POST", "/api/v1/auth/login", "").Code; got != http.StatusNoContent {
		t.Fatalf("login must stay open: got %d", got)
	}
}

func TestValuesCacheAndFallback(t *testing.T) {
	ctx := context.Background()
	mem := newMem()
	svc := NewService(mem)
	clock := time.Unix(0, 0)
	svc.now = func() time.Time { return clock }

	if svc.Int(ctx, "max_upload_mb") != 200 {
		t.Fatal("default upload limit")
	}
	// A write that bypasses the service is seen only after the TTL.
	mem.values["max_upload_mb"] = float64(50)
	if svc.Int(ctx, "max_upload_mb") != 200 {
		t.Fatal("expected cached value")
	}
	clock = clock.Add(CacheTTL)
	if svc.Int(ctx, "max_upload_mb") != 50 {
		t.Fatal("expected refreshed value")
	}
	req := httptest.NewRequest("POST", "/", nil)
	if svc.UploadLimit(req) != 50<<20 {
		t.Fatal("upload limit in bytes")
	}

	down := NewService(&failingStore{})
	if down.Bool(ctx, "maintenance_mode") || !down.Bool(ctx, "allow_registration") {
		t.Fatal("db failure must fall back to defaults")
	}
	pub := down.Public(ctx)
	if _, leaked := pub["max_upload_mb"]; leaked || pub["platform_name"] != "AB LEARNING" {
		t.Fatalf("public subset: %v", pub)
	}
}
