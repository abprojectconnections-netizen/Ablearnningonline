package payments

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/ablearning/api/internal/platform"
)

type tokenAsUser struct{}

func (tokenAsUser) Verify(token string) (int64, string, error) {
	switch token {
	case "user-1":
		return 1, "learner", nil
	case "user-2":
		return 2, "learner", nil
	}
	return 0, "", errors.New("bad token")
}

type payServer struct {
	h    http.Handler
	svc  *Service
	p    *SandboxProvider
	repo *fakeRepo
}

func newPayServer(t *testing.T) payServer {
	t.Helper()
	repo := newFakeRepo()
	svc, p := newSvc(repo)
	mux := http.NewServeMux()
	NewHandler(svc).RegisterRoutes(mux, platform.RequireAuth(tokenAsUser{}))
	return payServer{h: mux, svc: svc, p: p, repo: repo}
}

func (s payServer) send(method, path, token, key, body string, header http.Header) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	if key != "" {
		req.Header.Set("Idempotency-Key", key)
	}
	for k, v := range header {
		req.Header[k] = v
	}
	rec := httptest.NewRecorder()
	s.h.ServeHTTP(rec, req)
	return rec
}

func codeOf(t *testing.T, rec *httptest.ResponseRecorder) string {
	t.Helper()
	body := rec.Body.String()
	i := strings.Index(body, `"order_code":"`)
	if i < 0 {
		t.Fatalf("no order code in %s", body)
	}
	rest := body[i+len(`"order_code":"`):]
	return rest[:strings.Index(rest, `"`)]
}

func TestPaymentRoutesRequireToken(t *testing.T) {
	s := newPayServer(t)
	for _, rt := range [][2]string{
		{"POST", "/api/v1/checkout"},
		{"GET", "/api/v1/orders"},
		{"GET", "/api/v1/orders/X"},
		{"POST", "/api/v1/payments/sandbox/X/complete"},
	} {
		if rec := s.send(rt[0], rt[1], "", "", "{}", nil); rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s = %d, want 401", rt[0], rt[1], rec.Code)
		}
	}
}

func TestCheckoutHandlerFlow(t *testing.T) {
	s := newPayServer(t)
	rec := s.send("POST", "/api/v1/checkout", "user-1", "handler-key-1", `{"course_ids":[1],"method":"card"}`, nil)
	if rec.Code != http.StatusCreated {
		t.Fatalf("checkout = %d %s", rec.Code, rec.Body)
	}
	if !strings.Contains(rec.Body.String(), `"complete_url":"/api/v1/payments/sandbox/`) {
		t.Fatalf("sandbox order lacks its complete URL: %s", rec.Body)
	}
	code := codeOf(t, rec)

	if r := s.send("GET", "/api/v1/orders/"+code, "user-1", "", "", nil); r.Code != http.StatusOK {
		t.Fatalf("own order = %d", r.Code)
	}
	if r := s.send("GET", "/api/v1/orders/"+code, "user-2", "", "", nil); r.Code != http.StatusNotFound {
		t.Fatalf("someone else's order = %d, want 404", r.Code)
	}
	if r := s.send("GET", "/api/v1/orders", "user-1", "", "", nil); r.Code != http.StatusOK {
		t.Fatalf("list = %d", r.Code)
	}
	complete := "/api/v1/payments/sandbox/" + code + "/complete"
	if r := s.send("POST", complete, "user-1", "", `{"result":"maybe"}`, nil); r.Code != http.StatusBadRequest {
		t.Fatalf("unknown result = %d, want 400", r.Code)
	}
	if r := s.send("POST", complete, "user-1", "", `{"result":`, nil); r.Code != http.StatusBadRequest {
		t.Fatalf("malformed = %d, want 400", r.Code)
	}
	if r := s.send("POST", complete, "user-2", "", `{"result":"success"}`, nil); r.Code != http.StatusNotFound {
		t.Fatalf("other user completes = %d, want 404", r.Code)
	}
	if r := s.send("POST", complete, "user-1", "", `{"result":"success"}`, nil); r.Code != http.StatusOK || !s.repo.owned[1] {
		t.Fatalf("complete = %d %s", r.Code, r.Body)
	}
	if r := s.send("POST", complete, "user-1", "", `{"result":"success"}`, nil); r.Code != http.StatusConflict {
		t.Fatalf("complete twice = %d, want 409", r.Code)
	}
	// Buying what you own is a conflict, not a second charge.
	if r := s.send("POST", "/api/v1/checkout", "user-1", "handler-key-2", `{"course_ids":[1],"method":"card"}`, nil); r.Code != http.StatusConflict {
		t.Fatalf("buy owned course = %d, want 409", r.Code)
	}
}

func TestCheckoutHandlerRefusals(t *testing.T) {
	s := newPayServer(t)
	cases := []struct {
		name, key, body string
		want            int
	}{
		{"missing idempotency key", "", `{"course_ids":[1],"method":"card"}`, http.StatusBadRequest},
		{"malformed body", "handler-key-3", `{"course_ids":`, http.StatusBadRequest},
		{"draft course", "handler-key-4", `{"course_ids":[4],"method":"card"}`, http.StatusUnprocessableEntity},
		{"unknown coupon", "handler-key-5", `{"course_ids":[1],"method":"card","coupon_code":"NOPE"}`, http.StatusUnprocessableEntity},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if r := s.send("POST", "/api/v1/checkout", "user-1", c.key, c.body, nil); r.Code != c.want {
				t.Fatalf("= %d %s, want %d", r.Code, r.Body, c.want)
			}
		})
	}
	if r := s.send("GET", "/api/v1/orders/NOPE", "user-1", "", "", nil); r.Code != http.StatusNotFound {
		t.Fatalf("missing order = %d", r.Code)
	}
}

// The webhook is authenticated by its signature only: a valid signed event
// is applied once, a replay answers 200 without applying, a bad signature
// is 401.
func TestWebhookHandler(t *testing.T) {
	s := newPayServer(t)
	rec := s.send("POST", "/api/v1/checkout", "user-1", "handler-key-6", `{"course_ids":[2],"method":"card"}`, nil)
	code := codeOf(t, rec)
	body := `{"id":"evt_h1","type":"payment.succeeded","order_code":"` + code + `"}`
	signed := http.Header{SignatureHeader: {s.p.Sign([]byte(body), s.svc.now())}}
	path := "/api/v1/payments/webhook/sandbox"

	if r := s.send("POST", path, "", "", body, signed); r.Code != http.StatusOK || !strings.Contains(r.Body.String(), `"applied":true`) {
		t.Fatalf("first delivery = %d %s", r.Code, r.Body)
	}
	if r := s.send("POST", path, "", "", body, signed); r.Code != http.StatusOK || !strings.Contains(r.Body.String(), `"applied":false`) {
		t.Fatalf("replay = %d %s", r.Code, r.Body)
	}
	forged := http.Header{SignatureHeader: {"t=1800000000,v1=deadbeef"}}
	if r := s.send("POST", path, "", "", body, forged); r.Code != http.StatusUnauthorized {
		t.Fatalf("forged = %d, want 401", r.Code)
	}
	if !s.repo.owned[2] || s.repo.applied != 1 {
		t.Fatalf("owned=%v applied=%d", s.repo.owned, s.repo.applied)
	}
}

func TestMapErrorStatuses(t *testing.T) {
	cases := map[error]int{
		ErrInvalidRequest:    http.StatusBadRequest,
		ErrCourseUnavailable: http.StatusUnprocessableEntity,
		ErrBadCoupon:         http.StatusUnprocessableEntity,
		ErrAlreadyOwned:      http.StatusConflict,
		ErrNotPending:        http.StatusConflict,
		ErrOrderNotFound:     http.StatusNotFound,
		ErrNotSandbox:        http.StatusNotFound,
		ErrBadSignature:      http.StatusUnauthorized,
		ErrStaleEvent:        http.StatusUnauthorized,
	}
	for in, want := range cases {
		rec := httptest.NewRecorder()
		platform.WriteError(rec, mapError(in))
		if rec.Code != want {
			t.Errorf("%v -> %d, want %d", in, rec.Code, want)
		}
	}
	rec := httptest.NewRecorder()
	platform.WriteError(rec, mapError(errors.New("db down")))
	if rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), "db down") {
		t.Fatalf("unknown error -> %d %s", rec.Code, rec.Body)
	}
}
