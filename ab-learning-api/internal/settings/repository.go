package settings

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"strings"
)

type Store interface {
	Load(ctx context.Context) (map[string]Stored, error)
	// Save writes the changed values and one audit row in a transaction.
	Save(ctx context.Context, actorID int64, values map[string]any, changes map[string]any) error
	Audit(ctx context.Context, f AuditFilter) ([]AuditEntry, error)
}

type Repository struct{ db *sql.DB }

func NewRepository(db *sql.DB) *Repository { return &Repository{db: db} }

func (r *Repository) Load(ctx context.Context) (map[string]Stored, error) {
	rows, err := r.db.QueryContext(ctx, `SELECT s.setting_key, s.value, s.updated_at, COALESCE(u.email, '')
		FROM system_settings s LEFT JOIN users u ON u.id = s.updated_by`)
	if err != nil {
		return nil, fmt.Errorf("load settings: %w", err)
	}
	defer rows.Close()
	out := map[string]Stored{}
	for rows.Next() {
		var key string
		var raw []byte
		var st Stored
		if err := rows.Scan(&key, &raw, &st.UpdatedAt, &st.UpdatedBy); err != nil {
			return nil, err
		}
		if json.Unmarshal(raw, &st.Value) == nil {
			out[key] = st
		}
	}
	return out, rows.Err()
}

func (r *Repository) Save(ctx context.Context, actorID int64, values map[string]any, changes map[string]any) error {
	tx, err := r.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer func() { _ = tx.Rollback() }()
	for key, v := range values {
		b, err := json.Marshal(v)
		if err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `INSERT INTO system_settings (setting_key, value, updated_by) VALUES (?, ?, ?)
			ON DUPLICATE KEY UPDATE value = VALUES(value), updated_by = VALUES(updated_by)`, key, string(b), actorID); err != nil {
			return fmt.Errorf("save setting %s: %w", key, err)
		}
	}
	meta, err := json.Marshal(map[string]any{"changes": changes})
	if err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, `INSERT INTO audit_logs (actor_id, action, target_type, metadata)
		VALUES (?, 'settings.update', 'settings', ?)`, actorID, string(meta)); err != nil {
		return fmt.Errorf("audit settings: %w", err)
	}
	return tx.Commit()
}

func (r *Repository) Audit(ctx context.Context, f AuditFilter) ([]AuditEntry, error) {
	q := `SELECT a.id, COALESCE(u.email, 'system'), a.action, COALESCE(a.target_type, ''), a.target_id,
		a.metadata, a.created_at
		FROM audit_logs a LEFT JOIN users u ON u.id = a.actor_id WHERE 1 = 1`
	var args []any
	if f.Action != "" {
		if strings.HasSuffix(f.Action, ".") {
			q += ` AND a.action LIKE ?`
			args = append(args, strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(f.Action)+"%")
		} else {
			q += ` AND a.action = ?`
			args = append(args, f.Action)
		}
	}
	if f.Before > 0 {
		q += ` AND a.id < ?`
		args = append(args, f.Before)
	}
	q += ` ORDER BY a.id DESC LIMIT ?`
	args = append(args, f.Limit)
	rows, err := r.db.QueryContext(ctx, q, args...)
	if err != nil {
		return nil, fmt.Errorf("audit log: %w", err)
	}
	defer rows.Close()
	var out []AuditEntry
	for rows.Next() {
		var e AuditEntry
		var target sql.NullInt64
		var meta []byte
		if err := rows.Scan(&e.ID, &e.Actor, &e.Action, &e.TargetType, &target, &meta, &e.CreatedAt); err != nil {
			return nil, err
		}
		if target.Valid {
			e.TargetID = &target.Int64
		}
		if len(meta) > 0 {
			_ = json.Unmarshal(meta, &e.Metadata)
		}
		out = append(out, e)
	}
	return out, rows.Err()
}
