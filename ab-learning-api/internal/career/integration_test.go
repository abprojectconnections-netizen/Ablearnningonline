package career

import (
	"context"
	"fmt"
	"os"
	"testing"
	"time"

	"github.com/ablearning/api/internal/database"
)

// Runs only when TEST_DB_DSN points at a disposable database.
func TestCareerAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL career test")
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
	if err := database.SeedDevQuizzes(db); err != nil {
		t.Fatalf("seed quizzes: %v", err)
	}
	for i := 0; i < 2; i++ { // the second run must add nothing
		if err := database.SeedDevCareerPaths(db); err != nil {
			t.Fatalf("seed career paths (run %d): %v", i+1, err)
		}
	}
	var paths int
	_ = db.QueryRow(`SELECT COUNT(*) FROM career_paths`).Scan(&paths)
	if paths != 3 {
		t.Fatalf("career paths = %d, want 3 (seed must not duplicate)", paths)
	}

	res, err := db.Exec(`INSERT INTO users (role_id, email, password_hash, status)
		SELECT id, ?, 'x', 'active' FROM roles WHERE code = 'learner'`, fmt.Sprintf("career-%d@example.test", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	uid, _ := res.LastInsertId()
	res, _ = db.Exec(`INSERT INTO portfolios (user_id) VALUES (?)`, uid)
	pid, _ := res.LastInsertId()
	if _, err := db.Exec(`INSERT INTO portfolio_projects (portfolio_id, title, skill_tags) VALUES (?, 'API', JSON_ARRAY('go', 'Docker'))`, pid); err != nil {
		t.Fatal(err)
	}
	// A quiz attempt: MySQL passed (70), REST API not (40).
	var quizID int64
	if err := db.QueryRow(`SELECT id FROM quizzes ORDER BY id LIMIT 1`).Scan(&quizID); err != nil {
		t.Fatalf("need any quiz row: %v", err)
	}
	if _, err := db.Exec(`INSERT INTO quiz_attempts (quiz_id, user_id, answers, score_pct, passed, skill_breakdown)
		VALUES (?, ?, JSON_OBJECT(), 55, 0, JSON_OBJECT('MySQL', 70, 'REST API', 40))`, quizID, uid); err != nil {
		t.Fatal(err)
	}

	svc := NewService(NewRepository(db))
	ctx := context.Background()
	list, err := svc.List(ctx, uid)
	if err != nil {
		t.Fatal(err)
	}
	var backendID int64
	for _, p := range list {
		if p.Title == "Backend Developer" {
			backendID = p.ID
			if p.SkillCount != 4 || p.HaveCount != 3 || p.ProgressPct != 75 {
				t.Fatalf("backend path = %+v, want 3/4 = 75%%", p)
			}
		}
	}
	if backendID == 0 {
		t.Fatal("Backend Developer path missing")
	}
	d, err := svc.Detail(ctx, uid, backendID)
	if err != nil {
		t.Fatal(err)
	}
	for _, s := range d.Skills {
		if s.Name == "REST API" && s.Have {
			t.Fatal("a quiz skill under 60% must not count")
		}
		if s.Name == "MySQL" && !s.Have {
			t.Fatal("a quiz skill at 70% must count")
		}
	}
	if d.Courses == nil {
		t.Fatal("recommended_courses must be [] not null")
	}
}
