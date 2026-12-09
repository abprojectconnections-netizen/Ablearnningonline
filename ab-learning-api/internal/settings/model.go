// Package settings holds the admin-editable platform settings and the
// read-only audit log viewer. Every settings change writes an audit row in
// the same transaction.
package settings

import (
	"errors"
	"fmt"
	"net/mail"
	"strings"
	"time"
)

var ErrInvalid = errors.New("invalid settings")

// Definition describes one setting: its default and how to validate a value
// sent as JSON (strings, booleans and numbers decode to string, bool, float64).
type Definition struct {
	Key       string
	Label     string
	Default   any
	Normalise func(v any) (any, error)
}

func str(max int, check func(string) bool) func(any) (any, error) {
	return func(v any) (any, error) {
		s, ok := v.(string)
		if !ok {
			return nil, fmt.Errorf("%w: expected text", ErrInvalid)
		}
		s = strings.TrimSpace(s)
		if s == "" || len([]rune(s)) > max || (check != nil && !check(s)) {
			return nil, fmt.Errorf("%w: bad value", ErrInvalid)
		}
		return s, nil
	}
}

func boolean(v any) (any, error) {
	b, ok := v.(bool)
	if !ok {
		return nil, fmt.Errorf("%w: expected true or false", ErrInvalid)
	}
	return b, nil
}

func intRange(lo, hi int) func(any) (any, error) {
	return func(v any) (any, error) {
		f, ok := v.(float64)
		if !ok || f != float64(int(f)) || int(f) < lo || int(f) > hi {
			return nil, fmt.Errorf("%w: expected a whole number %d-%d", ErrInvalid, lo, hi)
		}
		return int(f), nil
	}
}

func isEmail(s string) bool {
	a, err := mail.ParseAddress(s)
	return err == nil && a.Address == s
}

// Definitions is the whitelist, in display order.
var Definitions = []Definition{
	{Key: "platform_name", Label: "ชื่อแพลตฟอร์ม", Default: "AB LEARNING", Normalise: str(100, nil)},
	{Key: "support_email", Label: "อีเมลฝ่ายช่วยเหลือ", Default: "support@ablearning.co", Normalise: str(200, isEmail)},
	{Key: "default_language", Label: "ภาษาเริ่มต้น", Default: "th",
		Normalise: str(5, func(s string) bool { return s == "th" || s == "en" })},
	{Key: "allow_registration", Label: "เปิดรับสมัครสมาชิกใหม่", Default: true, Normalise: boolean},
	{Key: "maintenance_mode", Label: "โหมดปิดปรับปรุง", Default: false, Normalise: boolean},
	{Key: "max_upload_mb", Label: "ขนาดไฟล์อัปโหลดสูงสุด (MB)", Default: 200, Normalise: intRange(1, 2048)},
	// Share of course revenue kept by the platform when payouts are
	// calculated. Changing it affects only payout runs made afterwards.
	{Key: "platform_fee_percent", Label: "ส่วนแบ่งแพลตฟอร์ม (%)", Default: 20, Normalise: intRange(0, 90)},
	// Share of a video's length that must pass (server clock) after the
	// learner opens it before it counts as completed. 0 = no check.
	{Key: "video_min_watch_pct", Label: "ต้องดูวิดีโออย่างน้อย (% ของความยาว, 0 = ไม่ตรวจ)", Default: 0, Normalise: intRange(0, 100)},
}

func definition(key string) (Definition, bool) {
	for _, d := range Definitions {
		if d.Key == key {
			return d, true
		}
	}
	return Definition{}, false
}

type Setting struct {
	Key       string     `json:"key"`
	Label     string     `json:"label"`
	Value     any        `json:"value"`
	IsDefault bool       `json:"is_default"`
	UpdatedAt *time.Time `json:"updated_at,omitempty"`
	UpdatedBy string     `json:"updated_by,omitempty"`
}

type Stored struct {
	Value     any
	UpdatedAt time.Time
	UpdatedBy string
}

type AuditEntry struct {
	ID         int64          `json:"id"`
	Actor      string         `json:"actor"`
	Action     string         `json:"action"`
	TargetType string         `json:"target_type"`
	TargetID   *int64         `json:"target_id,omitempty"`
	Metadata   map[string]any `json:"metadata,omitempty"`
	CreatedAt  time.Time      `json:"created_at"`
}

type AuditFilter struct {
	Action string // exact action, or a prefix ending in "." such as "user."
	Before int64  // only entries with a smaller id (keyset paging)
	Limit  int
}

type AuditPage struct {
	Items      []AuditEntry `json:"items"`
	NextBefore int64        `json:"next_before,omitempty"`
}
