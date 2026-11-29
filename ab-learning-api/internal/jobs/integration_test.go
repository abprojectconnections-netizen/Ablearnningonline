package jobs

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

// Runs only when TEST_DB_DSN points at a disposable database.
func TestJobsAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL jobs test")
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

	stamp := time.Now().UnixNano()
	var employerUser, employerID int64
	if err := db.QueryRow(`SELECT user_id, id FROM employers ORDER BY id LIMIT 1`).Scan(&employerUser, &employerID); err != nil {
		t.Fatalf("no employer in the dev seed: %v", err)
	}
	title := fmt.Sprintf("Go backend %d", stamp)
	res, err := db.Exec(`INSERT INTO jobs (employer_id, title, skill_tags, status) VALUES (?, ?, JSON_ARRAY('Go','MySQL','Docker'), 'open')`, employerID, title)
	if err != nil {
		t.Fatal(err)
	}
	jobID, _ := res.LastInsertId()

	res, err = db.Exec(`INSERT INTO users (role_id, email, password_hash, status)
		SELECT id, ?, 'x', 'active' FROM roles WHERE code = 'learner'`, fmt.Sprintf("jobs-%d@example.test", stamp))
	if err != nil {
		t.Fatal(err)
	}
	learner, _ := res.LastInsertId()

	svc := NewService(NewRepository(db))
	ctx := context.Background()

	list, err := svc.List(ctx, learner, fmt.Sprintf("%d", stamp))
	if err != nil || len(list) != 1 || list[0].ID != jobID || len(list[0].SkillTags) != 3 {
		t.Fatalf("search = %+v, %v", list, err)
	}
	if lit, _ := svc.List(ctx, learner, "%"); len(lit) != 0 {
		for _, j := range lit {
			if j.ID == jobID {
				t.Fatal("a literal % must not match every job")
			}
		}
	}
	if _, err := svc.Apply(ctx, learner, jobID); !errors.Is(err, ErrNoPortfolio) {
		t.Fatalf("apply without portfolio: %v", err)
	}

	res, err = db.Exec(`INSERT INTO portfolios (user_id, headline) VALUES (?, 'Go dev')`, learner)
	if err != nil {
		t.Fatal(err)
	}
	pid, _ := res.LastInsertId()
	if _, err := db.Exec(`INSERT INTO portfolio_projects (portfolio_id, title, skill_tags) VALUES (?, 'API', JSON_ARRAY('go','mysql'))`, pid); err != nil {
		t.Fatal(err)
	}

	before := 0
	_ = db.QueryRow(`SELECT COUNT(*) FROM notifications WHERE user_id = ? AND type = 'job_application'`, employerUser).Scan(&before)

	// Three concurrent applies by the same learner: exactly one lands.
	var wg sync.WaitGroup
	var mu sync.Mutex
	ok, dup := 0, 0
	for i := 0; i < 3; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, err := svc.Apply(ctx, learner, jobID)
			mu.Lock()
			defer mu.Unlock()
			switch {
			case err == nil:
				ok++
			case errors.Is(err, ErrAlreadyIn):
				dup++
			default:
				t.Errorf("apply: %v", err)
			}
		}()
	}
	wg.Wait()
	if ok != 1 || dup != 2 {
		t.Fatalf("concurrent applies: %d ok, %d duplicate; want 1 and 2", ok, dup)
	}

	j, _ := svc.Detail(ctx, learner, jobID)
	if !j.Applied || j.AppliedStatus != "submitted" || j.MatchScore == nil || *j.MatchScore != 66.67 && *j.MatchScore != 66.66 {
		t.Fatalf("detail after apply = %+v (score %v)", j, j.MatchScore)
	}
	after := 0
	_ = db.QueryRow(`SELECT COUNT(*) FROM notifications WHERE user_id = ? AND type = 'job_application'`, employerUser).Scan(&after)
	if after != before+1 {
		t.Fatalf("employer notifications %d -> %d, want +1", before, after)
	}
	mine, _ := svc.Mine(ctx, learner)
	if len(mine) != 1 || mine[0].ID != jobID {
		t.Fatalf("my applications = %+v", mine)
	}
}
