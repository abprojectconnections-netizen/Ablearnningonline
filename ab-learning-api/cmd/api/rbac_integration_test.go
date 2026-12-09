package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/ablearning/api/internal/config"
	"github.com/ablearning/api/internal/database"
	"github.com/ablearning/api/internal/security"
)

var allRoles = []string{"LEARNER", "INSTRUCTOR", "CORP_ADMIN", "CORP_MANAGER", "EMPLOYER", "ADMIN"}

// rbacRule: who may call an endpoint. Everyone else must get 403, and a
// request without a token 401. Paths use ids that do not exist, so allowed
// writes fail validation or with 404 and change nothing.
type rbacRule struct {
	method, path string
	allowed      []string
}

func only(roles ...string) []string { return roles }

var rbacMatrix = []rbacRule{
	// Admin
	{"GET", "/api/v1/admin/dashboard", only("ADMIN")},
	{"GET", "/api/v1/admin/users", only("ADMIN")},
	{"PUT", "/api/v1/admin/users/999999", only("ADMIN")},
	{"POST", "/api/v1/admin/users/999999/suspend", only("ADMIN")},
	{"GET", "/api/v1/admin/courses/pending", only("ADMIN")},
	{"POST", "/api/v1/admin/courses/999999/approve", only("ADMIN")},
	{"POST", "/api/v1/admin/courses/999999/reject", only("ADMIN")},
	{"GET", "/api/v1/admin/payments", only("ADMIN")},
	{"POST", "/api/v1/admin/payments/999999/refund", only("ADMIN")},
	{"GET", "/api/v1/admin/settings", only("ADMIN")},
	{"PUT", "/api/v1/admin/settings", only("ADMIN")},
	{"GET", "/api/v1/admin/audit-logs", only("ADMIN")},
	{"GET", "/api/v1/admin/payouts", only("ADMIN")},
	{"POST", "/api/v1/admin/payouts/run", only("ADMIN")},
	{"POST", "/api/v1/admin/payouts/999999/paid", only("ADMIN")},
	// Instructor
	{"GET", "/api/v1/instructor/dashboard", only("INSTRUCTOR")},
	{"GET", "/api/v1/instructor/revenue", only("INSTRUCTOR")},
	{"GET", "/api/v1/instructor/courses", only("INSTRUCTOR")},
	{"POST", "/api/v1/instructor/courses", only("INSTRUCTOR")},
	{"PUT", "/api/v1/instructor/courses/999999", only("INSTRUCTOR")},
	{"DELETE", "/api/v1/instructor/courses/999999", only("INSTRUCTOR")},
	{"POST", "/api/v1/instructor/courses/999999/submit", only("INSTRUCTOR")},
	{"POST", "/api/v1/course-sections", only("INSTRUCTOR")},
	{"DELETE", "/api/v1/lessons/999999", only("INSTRUCTOR")},
	{"GET", "/api/v1/instructor/lessons/999999/quiz", only("INSTRUCTOR")},
	{"PUT", "/api/v1/instructor/lessons/999999/quiz", only("INSTRUCTOR")},
	{"DELETE", "/api/v1/instructor/lessons/999999/quiz", only("INSTRUCTOR")},
	{"POST", "/api/v1/instructor/uploads/image", only("INSTRUCTOR")},
	{"GET", "/api/v1/instructor/live", only("INSTRUCTOR")},
	{"POST", "/api/v1/instructor/live", only("INSTRUCTOR")},
	{"PATCH", "/api/v1/instructor/live/999999/status", only("INSTRUCTOR")},
	// Corporate: managers read, only the org admin changes or spends budget
	{"GET", "/api/v1/corporate/dashboard", only("CORP_ADMIN", "CORP_MANAGER")},
	{"GET", "/api/v1/corporate/employees", only("CORP_ADMIN", "CORP_MANAGER")},
	{"POST", "/api/v1/corporate/employees", only("CORP_ADMIN")},
	{"PUT", "/api/v1/corporate/employees/999999", only("CORP_ADMIN")},
	{"GET", "/api/v1/corporate/learning-paths", only("CORP_ADMIN", "CORP_MANAGER")},
	{"POST", "/api/v1/corporate/learning-paths", only("CORP_ADMIN")},
	{"GET", "/api/v1/corporate/learning-paths/999999/assignments", only("CORP_ADMIN", "CORP_MANAGER")},
	{"POST", "/api/v1/corporate/learning-paths/999999/assignments", only("CORP_ADMIN")},
	{"DELETE", "/api/v1/corporate/learning-paths/999999/assignments/999999", only("CORP_ADMIN")},
	// Employer
	{"GET", "/api/v1/employer/dashboard", only("EMPLOYER")},
	{"GET", "/api/v1/employer/jobs", only("EMPLOYER")},
	{"POST", "/api/v1/employer/jobs", only("EMPLOYER")},
	{"GET", "/api/v1/employer/applications", only("EMPLOYER")},
	{"PUT", "/api/v1/employer/applications/999999", only("EMPLOYER")},
	{"GET", "/api/v1/employer/talent", only("EMPLOYER")},
	{"PUT", "/api/v1/employer/talent/999999/shortlist", only("EMPLOYER")},
	// Any signed-in user
	{"GET", "/api/v1/me/learning-paths", allRoles},
	{"POST", "/api/v1/ai/tutor", allRoles},
	{"GET", "/api/v1/notifications", allRoles},
	{"GET", "/api/v1/me/portfolio", allRoles},
}

// TestRBACMatrixAgainstMySQL sends every rule with no token and with a
// token for each role, through the same handler the server runs.
func TestRBACMatrixAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping RBAC matrix")
	}
	if err := database.Migrate(dsn, "../../db/migrations"); err != nil {
		t.Fatalf("migrate: %v", err)
	}
	db, err := database.Open(dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.SeedDev(db); err != nil {
		t.Fatalf("seed: %v", err)
	}

	const secret = "rbac-test-secret-0123456789abcdef"
	cfg := config.Config{
		Env: "test", JWTSecret: secret, UploadDir: t.TempDir(), MaxVideoMB: 10,
		RateLimitRequests: 1_000_000, RateLimitWindowSec: 60,
		PaymentMode: "sandbox", PaymentProvider: "sandbox", PaymentWebhookSecret: "rbac-webhook-secret",
		CORSAllowOrigin: "http://localhost",
	}
	handler := newHandler(cfg, db)

	emails := map[string]string{
		"LEARNER": "learner@ablearning.co", "INSTRUCTOR": "instructor@ablearning.co",
		"CORP_ADMIN": "corpadmin@ablearning.co", "CORP_MANAGER": "corpmanager@ablearning.co",
		"EMPLOYER": "employer@ablearning.co", "ADMIN": "admin@ablearning.co",
	}
	tokens := map[string]string{}
	for role, email := range emails {
		var id int64
		if err := db.QueryRow(`SELECT id FROM users WHERE email = ?`, email).Scan(&id); err != nil {
			t.Fatalf("seed user %s: %v", email, err)
		}
		tok, err := security.IssueToken(secret, id, role, "access", time.Hour)
		if err != nil {
			t.Fatal(err)
		}
		tokens[role] = tok
	}

	call := func(method, path, token string) int {
		var body *strings.Reader
		if method == http.MethodGet || method == http.MethodDelete {
			body = strings.NewReader("")
		} else {
			body = strings.NewReader("{}")
		}
		req := httptest.NewRequest(method, path, body)
		req.Header.Set("Content-Type", "application/json")
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		return rec.Code
	}

	for _, rule := range rbacMatrix {
		name := rule.method + " " + rule.path
		if got := call(rule.method, rule.path, ""); got != http.StatusUnauthorized {
			t.Errorf("%s without a token: got %d, want 401", name, got)
		}
		allowed := map[string]bool{}
		for _, r := range rule.allowed {
			allowed[r] = true
		}
		for _, role := range allRoles {
			got := call(rule.method, rule.path, tokens[role])
			switch {
			case allowed[role] && (got == http.StatusUnauthorized || got == http.StatusForbidden):
				t.Errorf("%s as %s: got %d, but this role is allowed", name, role, got)
			case !allowed[role] && got != http.StatusForbidden:
				t.Errorf("%s as %s: got %d, want 403", name, role, got)
			case got >= 500:
				t.Errorf("%s as %s: server error %d", name, role, got)
			}
		}
	}

	// A refresh token must not work as an access token.
	var adminID int64
	_ = db.QueryRow(`SELECT id FROM users WHERE email = 'admin@ablearning.co'`).Scan(&adminID)
	refresh, _ := security.IssueToken(secret, adminID, "ADMIN", "refresh", time.Hour)
	if got := call("GET", "/api/v1/admin/dashboard", refresh); got != http.StatusUnauthorized {
		t.Errorf("refresh token used as access token: got %d, want 401", got)
	}
	// A token signed with another secret is rejected.
	forged, _ := security.IssueToken("another-secret-0123456789abcdef!", adminID, "ADMIN", "access", time.Hour)
	if got := call("GET", "/api/v1/admin/dashboard", forged); got != http.StatusUnauthorized {
		t.Errorf("forged token: got %d, want 401", got)
	}
}
