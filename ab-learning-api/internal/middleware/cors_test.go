package middleware

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

func TestPreflightAllowsWhatTheWebAppSends(t *testing.T) {
	h := Common("http://localhost:56901", http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		t.Fatal("a preflight must not reach the handler")
	}))
	req := httptest.NewRequest(http.MethodOptions, "/api/v1/checkout", nil)
	req.Header.Set("Origin", "http://localhost:56901")
	req.Header.Set("Access-Control-Request-Method", "POST")
	req.Header.Set("Access-Control-Request-Headers", "authorization,content-type,idempotency-key")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)

	if rec.Code != http.StatusNoContent {
		t.Fatalf("preflight status %d", rec.Code)
	}
	headers := strings.ToLower(rec.Header().Get("Access-Control-Allow-Headers"))
	for _, want := range []string{"authorization", "content-type", "idempotency-key"} {
		if !strings.Contains(headers, want) {
			t.Errorf("Access-Control-Allow-Headers %q lacks %s", headers, want)
		}
	}
	methods := rec.Header().Get("Access-Control-Allow-Methods")
	for _, want := range []string{"GET", "POST", "PUT", "PATCH", "DELETE"} {
		if !strings.Contains(methods, want) {
			t.Errorf("Access-Control-Allow-Methods %q lacks %s", methods, want)
		}
	}
}

// Server-to-server headers that browsers never send to this API.
var notFromBrowsers = map[string]bool{
	"stripe-signature":         true, // Stripe webhook
	"x-sandbox-signature":      true, // sandbox webhook
	"x-ablearning-signature":   true,
	"x-forwarded-for":          true, // set by proxies
	"x-real-ip":                true,
	"origin":                   true, // set by the browser itself
	"access-control-request-*": true,
}

// Every request header a handler reads must be allowed by CORS, otherwise
// the web app's call is blocked by the browser before it reaches the API
// (this is how checkout broke: Idempotency-Key was missing).
func TestEveryRequestHeaderReadIsAllowedByCORS(t *testing.T) {
	allowed := strings.ToLower(platform.CORSAllowHeaders)
	read := regexp.MustCompile(`Header\.Get\("([^"]+)"\)`)
	err := filepath.WalkDir("..", func(path string, d os.DirEntry, err error) error {
		if err != nil || d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") {
			return err
		}
		src, err := os.ReadFile(path) // #nosec G304 -- walking this repository's own sources
		if err != nil {
			return err
		}
		for _, m := range read.FindAllStringSubmatch(string(src), -1) {
			h := strings.ToLower(m[1])
			if notFromBrowsers[h] || strings.HasPrefix(h, "access-control-request-") {
				continue
			}
			if !strings.Contains(allowed, h) {
				t.Errorf("%s reads header %q, which CORS does not allow (%s)", path, m[1], platform.CORSAllowHeaders)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
