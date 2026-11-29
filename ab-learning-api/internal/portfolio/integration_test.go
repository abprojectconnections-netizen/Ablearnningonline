package portfolio

import (
	"context"
	"errors"
	"fmt"
	"os"
	"testing"
	"time"

	"github.com/ablearning/api/internal/database"
)

// Runs only when TEST_DB_DSN points at a disposable database.
func TestPortfolioAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL portfolio test")
	}
	if err := database.Migrate(dsn, "../../db/migrations"); err != nil {
		t.Fatalf("migrate: %v", err)
	}
	db, err := database.Open(dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	mkUser := func(tag string) int64 {
		res, err := db.Exec(`INSERT INTO users (role_id, email, password_hash, status)
			SELECT id, ?, 'x', 'active' FROM roles WHERE code = 'learner'`,
			fmt.Sprintf("pf-%s-%d@example.test", tag, time.Now().UnixNano()))
		if err != nil {
			t.Fatal(err)
		}
		id, _ := res.LastInsertId()
		return id
	}
	owner, other := mkUser("owner"), mkUser("other")
	svc := NewService(NewRepository(db))
	ctx := context.Background()

	empty, err := svc.Get(ctx, owner)
	if err != nil || empty.Projects == nil || len(empty.Projects) != 0 {
		t.Fatalf("new user portfolio = %+v, %v", empty, err)
	}
	// First write is a project: the portfolio row is created on demand.
	p, err := svc.AddProject(ctx, owner, ProjectInput{Title: "ระบบจองคิว", SkillTags: []string{"Go", "go", "MySQL"}, ProjectURL: "https://github.com/x/q"})
	if err != nil {
		t.Fatal(err)
	}
	if len(p.Projects) != 1 || len(p.Projects[0].SkillTags) != 2 || p.Projects[0].ProjectURL != "https://github.com/x/q" {
		t.Fatalf("after add = %+v", p)
	}
	id := p.Projects[0].ID

	p, err = svc.SaveProfile(ctx, owner, ProfileInput{Headline: " Backend developer ", Summary: "Go + MySQL"})
	if err != nil || p.Headline != "Backend developer" || len(p.Projects) != 1 {
		t.Fatalf("save profile = %+v, %v", p, err)
	}
	p, _ = svc.SaveProfile(ctx, owner, ProfileInput{Headline: "Senior backend"})
	if p.Headline != "Senior backend" || p.Summary != "" {
		t.Fatalf("second save must overwrite: %+v", p)
	}

	if _, err := svc.UpdateProject(ctx, other, id, ProjectInput{Title: "mine now"}); !errors.Is(err, ErrNotFound) {
		t.Fatalf("other user update: %v", err)
	}
	if _, err := svc.DeleteProject(ctx, other, id); !errors.Is(err, ErrNotFound) {
		t.Fatalf("other user delete: %v", err)
	}
	p, err = svc.UpdateProject(ctx, owner, id, ProjectInput{Title: "ระบบจองคิว v2"})
	if err != nil || p.Projects[0].Title != "ระบบจองคิว v2" || len(p.Projects[0].SkillTags) != 0 || p.Projects[0].ProjectURL != "" {
		t.Fatalf("update = %+v, %v", p, err)
	}
	p, err = svc.DeleteProject(ctx, owner, id)
	if err != nil || len(p.Projects) != 0 {
		t.Fatalf("delete = %+v, %v", p, err)
	}
	if _, err := svc.DeleteProject(ctx, owner, id); !errors.Is(err, ErrNotFound) {
		t.Fatalf("second delete: %v", err)
	}
}
