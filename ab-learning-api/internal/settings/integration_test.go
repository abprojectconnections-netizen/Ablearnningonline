package settings

import (
	"context"
	"errors"
	"os"
	"testing"

	"github.com/ablearning/api/internal/database"
)

// Runs only when TEST_DB_DSN points at a disposable database.
func TestSettingsAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping MySQL settings test")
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
	var admin int64
	if err := db.QueryRow(`SELECT id FROM users WHERE email = 'admin@ablearning.co'`).Scan(&admin); err != nil {
		t.Fatal(err)
	}
	svc := NewService(NewRepository(db))
	ctx := context.Background()

	items, err := svc.Update(ctx, admin, map[string]any{"support_email": "help@ablearning.co", "max_upload_mb": 512.0})
	if err != nil {
		t.Fatal(err)
	}
	for _, s := range items {
		if s.Key == "max_upload_mb" && (s.Value != float64(512) && s.Value != 512) {
			t.Fatalf("max_upload_mb = %#v", s.Value)
		}
		if s.Key == "support_email" && (s.IsDefault || s.UpdatedBy != "admin@ablearning.co") {
			t.Fatalf("support_email = %+v", s)
		}
	}
	if _, err := svc.Update(ctx, admin, map[string]any{"support_email": "nope"}); !errors.Is(err, ErrInvalid) {
		t.Fatalf("bad email: %v", err)
	}

	page, err := svc.Audit(ctx, "settings.", 0, 10)
	if err != nil || len(page.Items) == 0 {
		t.Fatalf("audit = %+v, %v", page, err)
	}
	top := page.Items[0]
	changes, _ := top.Metadata["changes"].(map[string]any)
	if top.Action != "settings.update" || top.Actor != "admin@ablearning.co" || len(changes) != 2 {
		t.Fatalf("latest audit entry = %+v", top)
	}
	other, _ := svc.Audit(ctx, "user.", 0, 10)
	for _, e := range other.Items {
		if e.Action == "settings.update" {
			t.Fatal("the user. prefix filter returned a settings entry")
		}
	}
}
