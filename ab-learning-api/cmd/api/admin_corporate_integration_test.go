package main

import (
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"
)

// expect runs one request per row and checks only the status code: the
// error paths of the admin and corporate APIs (validation, not found,
// self-protection, bad ids) against the real database.
type expectRow struct {
	name, method, path, token string
	body                      any
	want                      int
}

func (a *apiHarness) expect(t *testing.T, rows []expectRow) {
	t.Helper()
	for _, r := range rows {
		got, raw := a.call(r.method, r.path, r.token, r.body)
		if got != r.want {
			t.Errorf("%s: %s %s = %d, want %d: %s", r.name, r.method, r.path, got, r.want, raw)
		}
	}
}

// TestAdminUserManagementAgainstMySQL: an admin finds a new user, changes
// their status, suspends them (they can no longer sign in) and reactivates
// them; the admin can never act on their own account; bad input is refused.
func TestAdminUserManagementAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	admin := a.tokenFor("admin@ablearning.co", "ADMIN")
	var adminID int64
	if err := a.db.QueryRow(`SELECT id FROM users WHERE email = 'admin@ablearning.co'`).Scan(&adminID); err != nil {
		t.Fatal(err)
	}

	email := fmt.Sprintf("managed-%d@example.test", time.Now().UnixNano())
	const password = "Managed-Pass-2026"
	var user struct {
		ID int64 `json:"id"`
	}
	got, raw := a.call("POST", "/api/v1/auth/register", "", map[string]string{
		"first_name": "Managed", "last_name": "User", "email": email, "password": password,
	})
	if got != http.StatusCreated && got != http.StatusOK {
		t.Fatalf("register: %d %s", got, raw)
	}
	if err := jsonInto(raw, &user); err != nil || user.ID == 0 {
		t.Fatalf("register body: %s", raw)
	}
	upath := fmt.Sprintf("/api/v1/admin/users/%d", user.ID)
	self := fmt.Sprintf("/api/v1/admin/users/%d", adminID)
	login := func() int {
		code, _ := a.call("POST", "/api/v1/auth/login", "", map[string]string{"identifier": email, "password": password})
		return code
	}

	var found []struct {
		ID    int64  `json:"id"`
		Email string `json:"email"`
	}
	a.must(http.StatusOK, "GET", "/api/v1/admin/users?q="+urlQuery(email), admin, nil, &found)
	if len(found) != 1 || found[0].ID != user.ID {
		t.Fatalf("search by e-mail = %+v", found)
	}
	a.must(http.StatusOK, "GET", "/api/v1/admin/users?role=LEARNER&status=active&page=2&limit=5", admin, nil, nil)
	a.must(http.StatusOK, "GET", upath, admin, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/admin/dashboard", admin, nil, nil)

	a.expect(t, []expectRow{
		{"unknown status filter", "GET", "/api/v1/admin/users?status=bogus", admin, nil, http.StatusUnprocessableEntity},
		{"bad user id", "GET", "/api/v1/admin/users/abc", admin, nil, http.StatusBadRequest},
		{"missing user", "GET", "/api/v1/admin/users/999999999", admin, nil, http.StatusNotFound},
		{"empty update", "PUT", upath, admin, map[string]any{}, http.StatusUnprocessableEntity},
		{"unknown role", "PUT", upath, admin, map[string]any{"role": "WIZARD"}, http.StatusUnprocessableEntity},
		{"unknown status", "PUT", upath, admin, map[string]any{"status": "gone"}, http.StatusUnprocessableEntity},
		{"malformed update", "PUT", upath, admin, "not-an-object", http.StatusBadRequest},
		{"update own account", "PUT", self, admin, map[string]any{"status": "suspended"}, http.StatusForbidden},
		{"suspend own account", "POST", self + "/suspend", admin, nil, http.StatusForbidden},
		{"suspend bad id", "POST", "/api/v1/admin/users/x/suspend", admin, nil, http.StatusBadRequest},
		{"learner cannot manage users", "GET", "/api/v1/admin/users", a.tokenFor("learner@ablearning.co", "LEARNER"), nil, http.StatusForbidden},
	})

	if login() != http.StatusOK {
		t.Fatal("new user cannot sign in")
	}
	var detail struct {
		Status string `json:"status"`
	}
	a.must(http.StatusOK, "POST", upath+"/suspend", admin, map[string]string{"reason": "Spam reports"}, &detail)
	if detail.Status != "suspended" {
		t.Fatalf("after suspend status = %q", detail.Status)
	}
	if code := login(); code == http.StatusOK {
		t.Fatal("a suspended user can still sign in")
	}
	a.must(http.StatusOK, "PUT", upath, admin, map[string]any{"status": "active"}, &detail)
	if detail.Status != "active" || login() != http.StatusOK {
		t.Fatalf("reactivated user: status %q, login %d", detail.Status, login())
	}

	var audited int
	if err := a.db.QueryRow(`SELECT COUNT(*) FROM audit_logs WHERE target_id = ? AND actor_id = ?`, user.ID, adminID).Scan(&audited); err != nil {
		t.Fatal(err)
	}
	if audited < 2 {
		t.Fatalf("audit rows for the managed user = %d, want >= 2", audited)
	}
}

// TestAdminPaymentsAndModerationErrorsAgainstMySQL covers the refusals of
// the payments and moderation endpoints.
func TestAdminPaymentsAndModerationErrorsAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	admin := a.tokenFor("admin@ablearning.co", "ADMIN")
	a.must(http.StatusOK, "GET", "/api/v1/admin/payments", admin, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/admin/payments?status=success", admin, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/admin/courses/pending?status=published", admin, nil, nil)
	a.expect(t, []expectRow{
		{"unknown payment status", "GET", "/api/v1/admin/payments?status=bogus", admin, nil, http.StatusUnprocessableEntity},
		{"refund without reason", "POST", "/api/v1/admin/payments/1/refund", admin, map[string]any{"reason": ""}, http.StatusUnprocessableEntity},
		{"refund negative amount", "POST", "/api/v1/admin/payments/1/refund", admin, map[string]any{"reason": "Customer request", "amount": -5}, http.StatusUnprocessableEntity},
		{"refund missing payment", "POST", "/api/v1/admin/payments/999999999/refund", admin, map[string]any{"reason": "Customer request"}, http.StatusNotFound},
		{"refund bad id", "POST", "/api/v1/admin/payments/x/refund", admin, map[string]any{"reason": "Customer request"}, http.StatusBadRequest},
		{"refund malformed", "POST", "/api/v1/admin/payments/1/refund", admin, "nope", http.StatusBadRequest},
		{"unknown moderation status", "GET", "/api/v1/admin/courses/pending?status=bogus", admin, nil, http.StatusUnprocessableEntity},
		{"reject without reason", "POST", "/api/v1/admin/courses/1/reject", admin, map[string]string{"reason": "x"}, http.StatusUnprocessableEntity},
		{"reject malformed", "POST", "/api/v1/admin/courses/1/reject", admin, "nope", http.StatusBadRequest},
		{"approve missing course", "POST", "/api/v1/admin/courses/999999999/approve", admin, nil, http.StatusNotFound},
		{"approve bad id", "POST", "/api/v1/admin/courses/x/approve", admin, nil, http.StatusBadRequest},
	})
}

// TestCorporateErrorsAgainstMySQL covers validation, missing records and
// the admin-only writes of the corporate API.
func TestCorporateErrorsAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	corp := a.tokenFor("corpadmin@ablearning.co", "CORP_ADMIN")
	manager := a.tokenFor("corpmanager@ablearning.co", "CORP_MANAGER")
	learner := a.tokenFor("learner@ablearning.co", "LEARNER")

	a.must(http.StatusOK, "GET", "/api/v1/corporate/dashboard", corp, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/corporate/dashboard", manager, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/corporate/employees?status=active", manager, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/corporate/learning-paths", manager, nil, nil)
	a.must(http.StatusOK, "GET", "/api/v1/me/learning-paths", learner, nil, nil)

	long := strings.Repeat("x", 301) // limits: goal 300, department 150
	a.expect(t, []expectRow{
		{"unknown employee status", "GET", "/api/v1/corporate/employees?status=bogus", corp, nil, http.StatusUnprocessableEntity},
		{"employee bad email", "POST", "/api/v1/corporate/employees", corp, map[string]string{"email": "nope", "role_in_org": "employee"}, http.StatusUnprocessableEntity},
		{"employee bad role", "POST", "/api/v1/corporate/employees", corp, map[string]string{"email": "learner@ablearning.co", "role_in_org": "boss"}, http.StatusUnprocessableEntity},
		{"employee long department", "POST", "/api/v1/corporate/employees", corp, map[string]string{"email": "learner@ablearning.co", "role_in_org": "employee", "department": long}, http.StatusUnprocessableEntity},
		{"employee malformed", "POST", "/api/v1/corporate/employees", corp, "nope", http.StatusBadRequest},
		{"manager cannot add employees", "POST", "/api/v1/corporate/employees", manager, map[string]string{"email": "learner@ablearning.co", "role_in_org": "employee"}, http.StatusForbidden},
		{"update bad id", "PUT", "/api/v1/corporate/employees/x", corp, map[string]string{"status": "active"}, http.StatusBadRequest},
		{"update bad status", "PUT", "/api/v1/corporate/employees/1", corp, map[string]string{"status": "gone"}, http.StatusUnprocessableEntity},
		{"update missing employee", "PUT", "/api/v1/corporate/employees/999999999", corp, map[string]string{"status": "inactive"}, http.StatusNotFound},
		{"path without name", "POST", "/api/v1/corporate/learning-paths", corp, map[string]any{"name": "", "course_ids": []int64{1}}, http.StatusUnprocessableEntity},
		{"path long goal", "POST", "/api/v1/corporate/learning-paths", corp, map[string]any{"name": "P", "goal": long, "course_ids": []int64{1}}, http.StatusUnprocessableEntity},
		{"path bad deadline", "POST", "/api/v1/corporate/learning-paths", corp, map[string]any{"name": "P", "deadline": "31/12/2026", "course_ids": []int64{1}}, http.StatusUnprocessableEntity},
		{"path without courses", "POST", "/api/v1/corporate/learning-paths", corp, map[string]any{"name": "P", "course_ids": []int64{}}, http.StatusUnprocessableEntity},
		{"path duplicate courses", "POST", "/api/v1/corporate/learning-paths", corp, map[string]any{"name": "P", "course_ids": []int64{1, 1}}, http.StatusUnprocessableEntity},
		{"assignments of missing path", "GET", "/api/v1/corporate/learning-paths/999999999/assignments", corp, nil, http.StatusNotFound},
		{"assignments bad path id", "GET", "/api/v1/corporate/learning-paths/x/assignments", corp, nil, http.StatusBadRequest},
		{"assign nobody", "POST", "/api/v1/corporate/learning-paths/1/assignments", corp, map[string]any{"organization_user_ids": []int64{}}, http.StatusUnprocessableEntity},
		{"assign bad ids", "POST", "/api/v1/corporate/learning-paths/1/assignments", corp, map[string]any{"organization_user_ids": []int64{-1}}, http.StatusUnprocessableEntity},
		{"manager cannot spend budget", "POST", "/api/v1/corporate/learning-paths/1/assignments", manager, map[string]any{"organization_user_ids": []int64{1}}, http.StatusForbidden},
		{"assign to missing path", "POST", "/api/v1/corporate/learning-paths/999999999/assignments", corp, map[string]any{"organization_user_ids": []int64{1}}, http.StatusNotFound},
		{"unassign missing", "DELETE", "/api/v1/corporate/learning-paths/999999999/assignments/1", corp, nil, http.StatusNotFound},
		{"unassign bad id", "DELETE", "/api/v1/corporate/learning-paths/1/assignments/x", corp, nil, http.StatusBadRequest},
		{"learner cannot read company data", "GET", "/api/v1/corporate/dashboard", learner, nil, http.StatusForbidden},
	})
}

// TestEmployerErrorsAgainstMySQL: validation of jobs and application
// moves, missing applications, and an employer-role account that has no
// employer profile yet (404 with a clear message, never a 500).
func TestEmployerErrorsAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	employer := a.tokenFor("employer@ablearning.co", "EMPLOYER")
	a.must(http.StatusOK, "GET", "/api/v1/employer/top-applicants", employer, nil, nil)

	email := fmt.Sprintf("unlinked-employer-%d@example.test", time.Now().UnixNano())
	if got, raw := a.call("POST", "/api/v1/auth/register", "", map[string]string{
		"first_name": "No", "last_name": "Profile", "email": email, "password": "Unlinked-Pass-2026",
	}); got != http.StatusCreated && got != http.StatusOK {
		t.Fatalf("register: %d %s", got, raw)
	}
	unlinked := a.tokenFor(email, "EMPLOYER")

	a.expect(t, []expectRow{
		{"title too short", "POST", "/api/v1/employer/jobs", employer, map[string]string{"title": "Go"}, http.StatusBadRequest},
		{"location too long", "POST", "/api/v1/employer/jobs", employer, map[string]string{"title": "Go dev", "location": strings.Repeat("x", 151)}, http.StatusBadRequest},
		{"job malformed", "POST", "/api/v1/employer/jobs", employer, "nope", http.StatusBadRequest},
		{"unknown application status", "PUT", "/api/v1/employer/applications/1", employer, map[string]string{"status": "maybe"}, http.StatusBadRequest},
		{"application malformed", "PUT", "/api/v1/employer/applications/1", employer, "nope", http.StatusBadRequest},
		{"application bad id", "PUT", "/api/v1/employer/applications/x", employer, map[string]string{"status": "reviewed"}, http.StatusBadRequest},
		{"missing application", "PUT", "/api/v1/employer/applications/999999999", employer, map[string]string{"status": "reviewed"}, http.StatusNotFound},
		{"unlinked dashboard", "GET", "/api/v1/employer/dashboard", unlinked, nil, http.StatusNotFound},
		{"unlinked jobs", "GET", "/api/v1/employer/jobs", unlinked, nil, http.StatusNotFound},
		{"unlinked create job", "POST", "/api/v1/employer/jobs", unlinked, map[string]string{"title": "Go developer"}, http.StatusNotFound},
		{"unlinked applications", "GET", "/api/v1/employer/applications", unlinked, nil, http.StatusNotFound},
		{"unlinked top applicants", "GET", "/api/v1/employer/top-applicants", unlinked, nil, http.StatusOK},
	})
}
