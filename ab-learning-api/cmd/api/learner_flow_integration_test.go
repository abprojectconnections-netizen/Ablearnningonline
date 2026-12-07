package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/ablearning/api/internal/config"
	"github.com/ablearning/api/internal/database"
)

// TestLearnerJourneyAgainstMySQL walks the main business flow through the
// real HTTP handler: register → sign in → home and catalog → buy a course
// (sandbox) → it appears in My Learning → finish every lesson → the
// certificate is issued and downloads as a PDF.
func TestLearnerJourneyAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set; skipping learner journey")
	}
	if err := database.Migrate(dsn, "../../db/migrations"); err != nil {
		t.Fatalf("migrate: %v", err)
	}
	db, err := database.Open(dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	// Same seed as the dev server (SEED_DEV): demo data plus lesson quizzes.
	if err := database.SeedDev(db); err != nil {
		t.Fatalf("seed: %v", err)
	}
	if err := database.SeedDevQuizzes(db); err != nil {
		t.Fatalf("seed quizzes: %v", err)
	}
	handler := newHandler(config.Config{
		Env: "test", JWTSecret: "journey-test-secret-0123456789abcd", UploadDir: t.TempDir(), MaxVideoMB: 10,
		RateLimitRequests: 1_000_000, RateLimitWindowSec: 60,
		PaymentMode: "sandbox", PaymentProvider: "sandbox", PaymentWebhookSecret: "journey-webhook-secret",
		CORSAllowOrigin: "http://localhost",
	}, db)

	token := ""
	do := func(method, path string, body any, headers ...string) (int, []byte) {
		t.Helper()
		var r io.Reader
		if body != nil {
			b, _ := json.Marshal(body)
			r = bytes.NewReader(b)
		}
		req := httptest.NewRequest(method, path, r)
		req.Header.Set("Content-Type", "application/json")
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		for i := 0; i+1 < len(headers); i += 2 {
			req.Header.Set(headers[i], headers[i+1])
		}
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		return rec.Code, rec.Body.Bytes()
	}
	must := func(want int, method, path string, body any, out any, headers ...string) {
		t.Helper()
		got, raw := do(method, path, body, headers...)
		if got != want {
			t.Fatalf("%s %s: status %d, want %d: %s", method, path, got, want, raw)
		}
		if out != nil {
			if err := json.Unmarshal(raw, out); err != nil {
				t.Fatalf("%s %s: decode: %v: %s", method, path, err, raw)
			}
		}
	}

	// 1. Register and sign in.
	email := fmt.Sprintf("journey-%d@example.test", time.Now().UnixNano())
	if got, raw := do("POST", "/api/v1/auth/register", map[string]string{
		"first_name": "Journey", "last_name": "Tester", "email": email, "password": "Journey-Pass-2026!",
	}); got != http.StatusCreated && got != http.StatusOK {
		t.Fatalf("register: %d %s", got, raw)
	}
	var login struct {
		AccessToken string `json:"access_token"`
	}
	must(http.StatusOK, "POST", "/api/v1/auth/login", map[string]string{"identifier": email, "password": "Journey-Pass-2026!"}, &login)
	if login.AccessToken == "" {
		t.Fatal("login returned no access token")
	}
	token = login.AccessToken
	must(http.StatusOK, "GET", "/api/v1/me", nil, nil)
	must(http.StatusOK, "GET", "/api/v1/home", nil, nil)

	// 2. Pick a paid published course that has lessons.
	var courseID int64
	if err := db.QueryRow(`SELECT c.id FROM courses c
		WHERE c.status = 'published' AND COALESCE(c.discount_price, c.price) > 0
		  AND EXISTS (SELECT 1 FROM course_sections s JOIN lessons l ON l.section_id = s.id WHERE s.course_id = c.id)
		ORDER BY c.id LIMIT 1`).Scan(&courseID); err != nil {
		t.Fatalf("no paid course with lessons in the seed: %v", err)
	}
	must(http.StatusOK, "GET", "/api/v1/courses", nil, nil)
	must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/courses/%d", courseID), nil, nil)
	var sections []struct {
		Lessons []struct {
			ID              int64  `json:"id"`
			Type            string `json:"type"`
			DurationSeconds int    `json:"duration_seconds"`
		} `json:"lessons"`
	}
	must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/courses/%d/curriculum", courseID), nil, &sections)

	// 3. Buy it in the sandbox.
	var order struct {
		Code   string `json:"order_code"`
		Status string `json:"status"`
	}
	key := fmt.Sprintf("journey-%d", time.Now().UnixNano())
	must(http.StatusCreated, "POST", "/api/v1/checkout", map[string]any{"course_ids": []int64{courseID}, "method": "card"}, &order, "Idempotency-Key", key)
	if order.Status != "pending" || order.Code == "" {
		t.Fatalf("order: %+v", order)
	}
	must(http.StatusOK, "POST", "/api/v1/payments/sandbox/"+order.Code+"/complete", map[string]string{"result": "success"}, &order)
	if order.Status != "paid" {
		t.Fatalf("order after payment: %+v", order)
	}

	// 4. It is in My Learning.
	var mine []struct {
		ID       int64   `json:"id"`
		Progress float64 `json:"progress"`
		Status   string  `json:"status"`
	}
	must(http.StatusOK, "GET", "/api/v1/me/courses", nil, &mine)
	found := false
	for _, c := range mine {
		found = found || c.ID == courseID
	}
	if !found {
		t.Fatalf("bought course missing from My Learning: %+v", mine)
	}

	// 5. Finish every lesson.
	lessons := 0
	for _, s := range sections {
		for _, l := range s.Lessons {
			lessons++
			must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/lessons/%d", l.ID), nil, nil)
			if l.Type == "quiz" {
				// A quiz lesson is completed by passing its quiz.
				var quiz struct {
					ID        int64 `json:"id"`
					Questions []struct {
						ID int64 `json:"id"`
					} `json:"questions"`
				}
				must(http.StatusOK, "GET", fmt.Sprintf("/api/v1/lessons/%d/quiz", l.ID), nil, &quiz)
				answers := map[string]string{}
				for _, q := range quiz.Questions {
					var correct string
					if err := db.QueryRow(`SELECT correct_choice FROM quiz_questions WHERE id = ?`, q.ID).Scan(&correct); err != nil {
						t.Fatal(err)
					}
					answers[fmt.Sprint(q.ID)] = correct
				}
				var result struct {
					Passed bool `json:"passed"`
				}
				must(http.StatusOK, "POST", fmt.Sprintf("/api/v1/quizzes/%d/submit", quiz.ID), map[string]any{"answers": answers}, &result)
				if !result.Passed {
					t.Fatalf("all-correct answers did not pass quiz %d", quiz.ID)
				}
				continue
			}
			if got, raw := do("POST", fmt.Sprintf("/api/v1/lessons/%d/progress", l.ID), map[string]any{
				"watched_seconds": l.DurationSeconds, "status": "completed",
			}); got != http.StatusOK && got != http.StatusCreated {
				t.Fatalf("progress lesson %d: %d %s", l.ID, got, raw)
			}
		}
	}
	if lessons == 0 {
		t.Fatal("curriculum had no lessons")
	}
	must(http.StatusOK, "GET", "/api/v1/me/courses", nil, &mine)
	for _, c := range mine {
		if c.ID == courseID && (c.Progress < 99.9 || c.Status != "completed") {
			t.Fatalf("after all lessons: %+v", c)
		}
	}

	// 6. Certificate issued and downloadable.
	var certs []struct {
		ID         int64  `json:"id"`
		CourseName string `json:"course_name"`
	}
	must(http.StatusOK, "GET", "/api/v1/certificates", nil, &certs)
	if len(certs) == 0 {
		t.Fatal("no certificate after completing the course")
	}
	got, raw := do("GET", fmt.Sprintf("/api/v1/certificates/%d/download", certs[0].ID), nil)
	if got != http.StatusOK || !strings.HasPrefix(string(raw), "%PDF") {
		t.Fatalf("certificate download: %d, starts %q", got, string(raw[:min(len(raw), 8)]))
	}

	// 7. Buying the same course again is refused, and the order is listed.
	key2 := fmt.Sprintf("journey-again-%d", time.Now().UnixNano())
	if got, raw := do("POST", "/api/v1/checkout", map[string]any{"course_ids": []int64{courseID}, "method": "card"}, "Idempotency-Key", key2); got < 400 || got >= 500 {
		t.Fatalf("buying an owned course: %d %s", got, raw)
	}
	must(http.StatusOK, "GET", "/api/v1/orders/"+order.Code, nil, nil)
}
