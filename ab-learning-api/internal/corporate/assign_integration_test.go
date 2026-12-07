package corporate

import (
	"context"
	"errors"
	"fmt"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/ablearning/api/internal/database"
)

// TestCorporateAssignAgainstMySQL: assigning a path enrolls employees and
// charges the budget once per seat, refuses to overspend (also when two
// admins assign at the same time), and employees see their paths.
func TestCorporateAssignAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL corporate test")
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
	exec := func(q string, args ...any) int64 {
		t.Helper()
		res, err := db.Exec(q, args...)
		if err != nil {
			t.Fatalf("%s: %v", q, err)
		}
		id, _ := res.LastInsertId()
		return id
	}
	stamp := time.Now().UnixNano()
	user := func(role, name string) int64 {
		return exec(`INSERT INTO users (role_id, email, password_hash, status) SELECT id, ?, 'x', 'active' FROM roles WHERE code = ?`,
			fmt.Sprintf("corp-%s-%d@example.test", name, stamp), role)
	}
	var category int64
	if err := db.QueryRow(`SELECT id FROM categories ORDER BY id LIMIT 1`).Scan(&category); err != nil {
		t.Fatal(err)
	}
	instr := exec(`INSERT INTO instructors (user_id) VALUES (?)`, user("instructor", "instr"))
	course := exec(`INSERT INTO courses (instructor_id, category_id, title, slug, price, discount_price, status) VALUES (?, ?, 'Seat course', ?, 900, 700, 'published')`,
		instr, category, fmt.Sprintf("corp-seat-%d", stamp))

	org := exec(`INSERT INTO organizations (name, training_budget) VALUES (?, 1000)`, fmt.Sprintf("Corp %d", stamp))
	admin := user("corp_admin", "admin")
	exec(`INSERT INTO organization_users (organization_id, user_id, role_in_org) VALUES (?, ?, 'admin')`, org, admin)
	employee := func(name string) (orgUser, userID int64) {
		userID = user("learner", name)
		orgUser = exec(`INSERT INTO organization_users (organization_id, user_id, role_in_org) VALUES (?, ?, 'employee')`, org, userID)
		return orgUser, userID
	}
	ouA, userA := employee("a")
	ouB, userB := employee("b")
	ouC, _ := employee("c")
	ouD, _ := employee("d")
	path := exec(`INSERT INTO learning_paths (organization_id, name, deadline) VALUES (?, 'Seats', '2030-01-31')`, org)
	exec(`INSERT INTO learning_path_courses (learning_path_id, course_id) VALUES (?, ?)`, path, course)

	svc := NewService(NewRepository(db))
	ctx := context.Background()
	budget := func() float64 {
		var b float64
		_ = db.QueryRow(`SELECT training_budget FROM organizations WHERE id = ?`, org).Scan(&b)
		return b
	}

	// 1. Two seats at the discounted 700 = 1400 > 1000: refused, nothing changes.
	_, err = svc.Assign(ctx, admin, path, AssignInput{OrgUserIDs: []int64{ouA, ouB}})
	var be BudgetError
	if !errors.As(err, &be) || be.Needed != 1400 || be.Available != 1000 {
		t.Fatalf("over budget: %v", err)
	}
	var enrolled int
	_ = db.QueryRow(`SELECT COUNT(*) FROM enrollments WHERE course_id = ?`, course).Scan(&enrolled)
	if enrolled != 0 || budget() != 1000 {
		t.Fatalf("refused assignment changed data: enrolled=%d budget=%v", enrolled, budget())
	}

	// 2. B already bought the course: only A's seat is charged.
	exec(`INSERT INTO enrollments (user_id, course_id) VALUES (?, ?)`, userB, course)
	res, err := svc.Assign(ctx, admin, path, AssignInput{OrgUserIDs: []int64{ouA, ouB, ouA}})
	if err != nil || res.Assigned != 2 || res.NewEnrollments != 1 || res.Charged != 700 || res.BudgetLeft != 300 {
		t.Fatalf("assign: %+v %v", res, err)
	}
	// 3. Assigning again is free.
	res, err = svc.Assign(ctx, admin, path, AssignInput{OrgUserIDs: []int64{ouA, ouB}})
	if err != nil || res.AlreadyAssigned != 2 || res.Charged != 0 || budget() != 300 {
		t.Fatalf("re-assign: %+v %v", res, err)
	}

	// 4. Progress and the learner's own view.
	exec(`UPDATE enrollments SET progress_pct = 50 WHERE user_id = ? AND course_id = ?`, userA, course)
	list, err := svc.Assignments(ctx, admin, path)
	if err != nil || len(list) != 2 {
		t.Fatalf("assignments: %+v %v", list, err)
	}
	for _, a := range list {
		if a.OrgUserID == ouA && (a.ProgressPct != 50 || a.CoursesTotal != 1) {
			t.Fatalf("progress of A: %+v", a)
		}
	}
	mine, err := svc.MyPaths(ctx, userA)
	if err != nil || len(mine) != 1 || mine[0].ProgressPct != 50 || mine[0].Courses[0].ID != course {
		t.Fatalf("my paths: %+v %v", mine, err)
	}

	// 5. Two admins assigning at once cannot overspend 300 (one seat costs 700).
	exec(`UPDATE organizations SET training_budget = 1000 WHERE id = ?`, org)
	var wg sync.WaitGroup
	var mu sync.Mutex
	var ok, refused int
	for _, ou := range []int64{ouC, ouD} {
		wg.Add(1)
		go func(ou int64) {
			defer wg.Done()
			_, err := svc.Assign(ctx, admin, path, AssignInput{OrgUserIDs: []int64{ou}})
			mu.Lock()
			defer mu.Unlock()
			if err == nil {
				ok++
			} else if errors.As(err, new(BudgetError)) {
				refused++
			} else {
				t.Errorf("concurrent assign: %v", err)
			}
		}(ou)
	}
	wg.Wait()
	if ok != 1 || refused != 1 || budget() != 300 {
		t.Fatalf("concurrent: ok=%d refused=%d budget=%v", ok, refused, budget())
	}

	// 6. Unassigning keeps the paid enrollment; strangers are refused.
	if err := svc.Unassign(ctx, admin, path, ouA); err != nil {
		t.Fatal(err)
	}
	if mine, _ := svc.MyPaths(ctx, userA); len(mine) != 0 {
		t.Fatalf("unassigned path still listed: %+v", mine)
	}
	_ = db.QueryRow(`SELECT COUNT(*) FROM enrollments WHERE user_id = ? AND course_id = ?`, userA, course).Scan(&enrolled)
	if enrolled != 1 {
		t.Fatal("unassigning must not remove the paid enrollment")
	}
	other := exec(`INSERT INTO organizations (name, training_budget) VALUES (?, 99999)`, fmt.Sprintf("Other %d", stamp))
	stranger := exec(`INSERT INTO organization_users (organization_id, user_id) VALUES (?, ?)`, other, user("learner", "stranger"))
	if _, err := svc.Assign(ctx, admin, path, AssignInput{OrgUserIDs: []int64{stranger}}); !errors.Is(err, ErrNotFound) {
		t.Fatalf("employee of another organization: %v", err)
	}
	// The dashboard reports the same figures the app shows.
	dash, err := svc.Dashboard(ctx, admin)
	if err != nil {
		t.Fatal(err)
	}
	if dash.OrganizationName != fmt.Sprintf("Corp %d", stamp) || dash.TrainingBudget != 300 ||
		dash.RegisteredEmployees != 5 || dash.Enrollments != 3 {
		t.Fatalf("dashboard: %+v", dash)
	}

	var charges, audits int
	_ = db.QueryRow(`SELECT COUNT(*) FROM corporate_enrollment_charges WHERE organization_id = ?`, org).Scan(&charges)
	_ = db.QueryRow(`SELECT COUNT(*) FROM audit_logs WHERE action IN ('corporate.assign','corporate.unassign') AND target_id = ?`, path).Scan(&audits)
	if charges != 2 || audits < 4 {
		t.Fatalf("charges=%d audits=%d", charges, audits)
	}
}
