package talent

import (
	"context"
	"fmt"
	"os"
	"testing"
	"time"

	"github.com/ablearning/api/internal/database"
	"github.com/ablearning/api/internal/portfolio"
)

// TestTalentAgainstMySQL: only opted-in learners are found, by text and by
// skill tag; the shortlist is per employer.
func TestTalentAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL talent test")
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
	var employerUser int64
	if err := db.QueryRow(`SELECT user_id FROM employers ORDER BY id LIMIT 1`).Scan(&employerUser); err != nil {
		t.Fatalf("no employer in seed data: %v", err)
	}

	ctx := context.Background()
	stamp := time.Now().UnixNano()
	tag := fmt.Sprintf("Skill%d", stamp) // unique, so earlier runs do not interfere
	pf := portfolio.NewService(portfolio.NewRepository(db))
	learner := func(name string, open bool) int64 {
		res, err := db.Exec(`INSERT INTO users (role_id, email, password_hash, status) SELECT id, ?, 'x', 'active' FROM roles WHERE code = 'learner'`,
			fmt.Sprintf("talent-%s-%d@example.test", name, stamp))
		if err != nil {
			t.Fatal(err)
		}
		id, _ := res.LastInsertId()
		if _, err := db.Exec(`INSERT INTO profiles (user_id, first_name, last_name) VALUES (?, ?, 'Tester')`, id, name); err != nil {
			t.Fatal(err)
		}
		if _, err := pf.SaveProfile(ctx, id, portfolio.ProfileInput{Headline: "Backend dev " + tag, OpenToWork: &open}); err != nil {
			t.Fatal(err)
		}
		if _, err := pf.AddProject(ctx, id, portfolio.ProjectInput{Title: "API", SkillTags: []string{tag, "Go"}}); err != nil {
			t.Fatal(err)
		}
		return id
	}
	visible := learner("Visible", true)
	hidden := learner("Hidden", false)

	svc := NewService(NewRepository(db))
	for _, q := range []Query{{Skill: tag}, {Text: tag}} {
		page, err := svc.Search(ctx, employerUser, q)
		if err != nil {
			t.Fatal(err)
		}
		found := map[int64]Candidate{}
		for _, c := range page.Items {
			found[c.UserID] = c
		}
		c, ok := found[visible]
		if !ok {
			t.Fatalf("query %+v: opted-in learner missing", q)
		}
		if _, leaked := found[hidden]; leaked {
			t.Fatalf("query %+v: learner who did not opt in was returned", q)
		}
		if c.DisplayName != "Visible T." || c.ProjectCount != 1 || len(c.Skills) != 2 || c.Shortlisted {
			t.Fatalf("candidate = %+v", c)
		}
	}
	// Skill matching ignores case.
	if page, _ := svc.Search(ctx, employerUser, Query{Skill: "skill" + fmt.Sprint(stamp)}); len(page.Items) != 1 {
		t.Fatalf("case-insensitive skill: %+v", page.Items)
	}

	if err := svc.Shortlist(ctx, employerUser, hidden, true); err != ErrNotFound {
		t.Fatalf("shortlisting a hidden learner: %v", err)
	}
	if err := svc.Shortlist(ctx, employerUser, visible, true); err != nil {
		t.Fatal(err)
	}
	if err := svc.Shortlist(ctx, employerUser, visible, true); err != nil {
		t.Fatalf("shortlisting twice must be harmless: %v", err)
	}
	page, err := svc.Search(ctx, employerUser, Query{Shortlist: true, Skill: tag})
	if err != nil || len(page.Items) != 1 || !page.Items[0].Shortlisted {
		t.Fatalf("shortlist view: %+v %v", page, err)
	}

	// Opting out hides the learner again, even from the shortlist view.
	off := false
	if _, err := pf.SaveProfile(ctx, visible, portfolio.ProfileInput{Headline: "Backend dev " + tag, OpenToWork: &off}); err != nil {
		t.Fatal(err)
	}
	if page, _ := svc.Search(ctx, employerUser, Query{Shortlist: true, Skill: tag}); len(page.Items) != 0 {
		t.Fatalf("opted-out learner still visible: %+v", page.Items)
	}
	// Saving the profile without the flag keeps the earlier choice.
	if _, err := pf.SaveProfile(ctx, visible, portfolio.ProfileInput{Headline: "Renamed " + tag}); err != nil {
		t.Fatal(err)
	}
	got, _ := pf.Get(ctx, visible)
	if got.OpenToWork {
		t.Fatal("omitting open_to_work must not change it")
	}
}
