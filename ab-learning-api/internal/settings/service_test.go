package settings

import (
	"bytes"
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/ablearning/api/internal/platform"
)

type memStore struct {
	values map[string]any
	audits []AuditEntry
	saves  int
}

func newMem() *memStore { return &memStore{values: map[string]any{}} }

func (m *memStore) Load(context.Context) (map[string]Stored, error) {
	out := map[string]Stored{}
	for k, v := range m.values {
		out[k] = Stored{Value: v, UpdatedAt: time.Now(), UpdatedBy: "admin@x"}
	}
	return out, nil
}

func (m *memStore) Save(_ context.Context, actor int64, values, changes map[string]any) error {
	m.saves++
	for k, v := range values {
		m.values[k] = v
	}
	m.audits = append(m.audits, AuditEntry{ID: int64(len(m.audits) + 1), Action: "settings.update", Metadata: map[string]any{"changes": changes}})
	return nil
}

func (m *memStore) Audit(_ context.Context, f AuditFilter) ([]AuditEntry, error) {
	var out []AuditEntry
	for i := len(m.audits) - 1; i >= 0 && len(out) < f.Limit; i-- {
		if f.Before == 0 || m.audits[i].ID < f.Before {
			out = append(out, m.audits[i])
		}
	}
	return out, nil
}

func value(items []Setting, key string) any {
	for _, s := range items {
		if s.Key == key {
			return s.Value
		}
	}
	return nil
}

func TestDefaultsAndValidation(t *testing.T) {
	svc := NewService(newMem())
	ctx := context.Background()
	items, _ := svc.List(ctx)
	if len(items) != len(Definitions) || value(items, "platform_name") != "AB LEARNING" || !items[0].IsDefault {
		t.Fatalf("defaults = %+v", items)
	}
	bad := []map[string]any{
		{},
		{"unknown_key": "x"},
		{"support_email": "not-an-email"},
		{"default_language": "fr"},
		{"maintenance_mode": "yes"},
		{"max_upload_mb": 0.0},
		{"max_upload_mb": 10.5},
		{"platform_name": "   "},
		{"platform_name": "ok", "max_upload_mb": 99999.0}, // one bad value refuses all
	}
	for i, in := range bad {
		if _, err := svc.Update(ctx, 1, in); !errors.Is(err, ErrInvalid) {
			t.Errorf("case %d: err = %v, want ErrInvalid", i, err)
		}
	}
	items, _ = svc.List(ctx)
	if value(items, "platform_name") != "AB LEARNING" {
		t.Fatal("a refused update must not change anything")
	}
}

func TestUpdateSavesOnlyChangesAndAudits(t *testing.T) {
	store := newMem()
	svc := NewService(store)
	ctx := context.Background()
	items, err := svc.Update(ctx, 1, map[string]any{
		"platform_name":    "  AB Academy ",
		"maintenance_mode": true,
		"max_upload_mb":    200.0, // same as the default: not a change
	})
	if err != nil {
		t.Fatal(err)
	}
	if value(items, "platform_name") != "AB Academy" || value(items, "maintenance_mode") != true {
		t.Fatalf("after update = %+v", items)
	}
	changes := store.audits[0].Metadata["changes"].(map[string]any)
	if len(changes) != 2 || changes["max_upload_mb"] != nil {
		t.Fatalf("audited changes = %+v, want only the two real changes", changes)
	}
	if _, err := svc.Update(ctx, 1, map[string]any{"maintenance_mode": true}); err != nil {
		t.Fatal(err)
	}
	if store.saves != 1 {
		t.Fatalf("saves = %d: an update that changes nothing must not save or audit", store.saves)
	}
}

func TestAuditPaging(t *testing.T) {
	store := newMem()
	for i := 1; i <= 5; i++ {
		store.audits = append(store.audits, AuditEntry{ID: int64(i), Action: "user.update"})
	}
	svc := NewService(store)
	page, _ := svc.Audit(context.Background(), "", 0, 2)
	if len(page.Items) != 2 || page.Items[0].ID != 5 || page.NextBefore != 4 {
		t.Fatalf("page 1 = %+v", page)
	}
	page, _ = svc.Audit(context.Background(), "", page.NextBefore, 10)
	if len(page.Items) != 3 || page.NextBefore != 0 {
		t.Fatalf("page 2 = %+v", page)
	}
}

type fakeVerifier struct{}

func (fakeVerifier) Verify(tok string) (int64, string, error) {
	switch tok {
	case "admin":
		return 1, "ADMIN", nil
	case "learner":
		return 2, "LEARNER", nil
	}
	return 0, "", errors.New("bad token")
}

func TestHTTPIsAdminOnly(t *testing.T) {
	mux := http.NewServeMux()
	NewHandler(NewService(newMem())).RegisterRoutes(mux, platform.RequireAuth(fakeVerifier{}))
	srv := httptest.NewServer(mux)
	defer srv.Close()
	do := func(method, path, token, body string) int {
		req, _ := http.NewRequest(method, srv.URL+path, bytes.NewBufferString(body))
		req.Header.Set("Content-Type", "application/json")
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		return resp.StatusCode
	}
	cases := []struct {
		name, method, path, token, body string
		want                            int
	}{
		{"anonymous", "GET", "/api/v1/admin/settings", "", "", 401},
		{"learner", "GET", "/api/v1/admin/settings", "learner", "", 403},
		{"learner update", "PUT", "/api/v1/admin/settings", "learner", `{"maintenance_mode":true}`, 403},
		{"learner audit", "GET", "/api/v1/admin/audit-logs", "learner", "", 403},
		{"admin list", "GET", "/api/v1/admin/settings", "admin", "", 200},
		{"admin bad", "PUT", "/api/v1/admin/settings", "admin", `{"max_upload_mb":-1}`, 400},
		{"admin ok", "PUT", "/api/v1/admin/settings", "admin", `{"maintenance_mode":true}`, 200},
		{"admin audit", "GET", "/api/v1/admin/audit-logs?action=settings.", "admin", "", 200},
	}
	for _, c := range cases {
		if got := do(c.method, c.path, c.token, c.body); got != c.want {
			t.Errorf("%s: status %d, want %d", c.name, got, c.want)
		}
	}
}
