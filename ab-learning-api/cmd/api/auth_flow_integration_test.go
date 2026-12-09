package main

import (
	"bytes"
	"fmt"
	"log"
	"net/http"
	"regexp"
	"sync"
	"testing"
	"time"
)

// TestAccountSecurityJourneyAgainstMySQL: sign-up codes are burned after
// too many wrong guesses and can be re-sent; a forgotten password is reset
// once with the e-mailed token, which also signs out older sessions.
func TestAccountSecurityJourneyAgainstMySQL(t *testing.T) {
	a := newHarness(t)
	var logs syncBuffer
	previous := log.Writer()
	log.SetOutput(&logs)
	t.Cleanup(func() { log.SetOutput(previous) })

	email := fmt.Sprintf("security-%d@example.test", time.Now().UnixNano())
	var user struct {
		ID int64 `json:"id"`
	}
	got, raw := a.call("POST", "/api/v1/auth/register", "", map[string]string{
		"first_name": "Sec", "last_name": "Tester", "email": email, "password": "First-Pass-2026",
	})
	if got != http.StatusCreated && got != http.StatusOK {
		t.Fatalf("register: %d %s", got, raw)
	}
	_ = jsonInto(raw, &user)
	if got, _ := a.call("POST", "/api/v1/auth/register", "", map[string]string{
		"first_name": "Sec", "last_name": "Tester", "email": email, "password": "First-Pass-2026",
	}); got != http.StatusConflict {
		t.Fatalf("registering the same e-mail twice: %d", got)
	}
	code := func() string {
		var c string
		if err := a.db.QueryRow(`SELECT code FROM otp_verifications WHERE user_id = ? ORDER BY id DESC LIMIT 1`, user.ID).Scan(&c); err != nil {
			t.Fatal(err)
		}
		return c
	}
	first := code()
	wrong := "000000"
	if first == wrong {
		wrong = "111111"
	}

	// Five wrong guesses burn the code, so the right one no longer works.
	for i := 0; i < 5; i++ {
		if got, _ := a.call("POST", "/api/v1/auth/verify-otp", "", map[string]any{"user_id": user.ID, "code": wrong}); got != http.StatusUnprocessableEntity {
			t.Fatalf("wrong code %d: %d", i+1, got)
		}
	}
	if got, _ := a.call("POST", "/api/v1/auth/verify-otp", "", map[string]any{"user_id": user.ID, "code": first}); got != http.StatusUnprocessableEntity {
		t.Fatalf("burned code still accepted: %d", got)
	}
	// Re-sending is throttled; after the gap a new code works.
	if got, _ := a.call("POST", "/api/v1/auth/resend-otp", "", map[string]any{"user_id": user.ID}); got != http.StatusTooManyRequests {
		t.Fatalf("immediate resend: %d", got)
	}
	if _, err := a.db.Exec(`UPDATE otp_verifications SET created_at = created_at - INTERVAL 2 MINUTE WHERE user_id = ?`, user.ID); err != nil {
		t.Fatal(err)
	}
	a.must(http.StatusOK, "POST", "/api/v1/auth/resend-otp", "", map[string]any{"user_id": user.ID}, nil)
	a.must(http.StatusOK, "POST", "/api/v1/auth/verify-otp", "", map[string]any{"user_id": user.ID, "code": code()}, nil)

	// Sign in, keep the session, onboarding and profile.
	var session struct {
		AccessToken  string `json:"access_token"`
		RefreshToken string `json:"refresh_token"`
	}
	a.must(http.StatusOK, "POST", "/api/v1/auth/login", "", map[string]string{"identifier": email, "password": "First-Pass-2026"}, &session)
	oldRefresh := session.RefreshToken
	a.must(http.StatusOK, "POST", "/api/v1/me/preferences", session.AccessToken, map[string]any{
		"interests": []string{"Go"}, "level": "Beginner", "goal": "Get a Job",
	}, nil)
	a.must(http.StatusOK, "PUT", "/api/v1/me", session.AccessToken, map[string]string{"first_name": "Secure", "last_name": "Tester"}, nil)
	if got, _ := a.call("POST", "/api/v1/auth/login", "", map[string]string{"identifier": email, "password": "wrong-password"}); got != http.StatusUnauthorized {
		t.Fatalf("wrong password: %d", got)
	}

	// Forgot password → reset with the e-mailed token (from the dev log).
	time.Sleep(1100 * time.Millisecond) // the reset must be later than the old token's iat (seconds)
	a.must(http.StatusOK, "POST", "/api/v1/auth/forgot-password", "", map[string]string{"email": email}, nil)
	a.must(http.StatusOK, "POST", "/api/v1/auth/forgot-password", "", map[string]string{"email": "nobody@example.test"}, nil) // no account enumeration
	// The e-mail goes out in the background (no timing signal): wait for it.
	resetRe := regexp.MustCompile(`reset token for ` + regexp.QuoteMeta(email) + `: ([0-9a-f]{64})`)
	var m []string
	for i := 0; i < 50 && m == nil; i++ {
		if m = resetRe.FindStringSubmatch(logs.String()); m == nil {
			time.Sleep(100 * time.Millisecond)
		}
	}
	if m == nil {
		t.Fatalf("reset token not delivered; log: %s", logs.String())
	}
	if got, _ := a.call("POST", "/api/v1/auth/reset-password", "", map[string]string{"token": m[1], "password": "short"}); got != http.StatusUnprocessableEntity {
		t.Fatalf("short new password: %d", got)
	}
	a.must(http.StatusOK, "POST", "/api/v1/auth/reset-password", "", map[string]string{"token": m[1], "password": "Second-Pass-2026"}, nil)
	if got, _ := a.call("POST", "/api/v1/auth/reset-password", "", map[string]string{"token": m[1], "password": "Third-Pass-2026"}); got != http.StatusUnprocessableEntity {
		t.Fatalf("reusing the reset token: %d", got)
	}

	// The old session is signed out; old password refused, new one works.
	if got, _ := a.call("POST", "/api/v1/auth/refresh", "", map[string]string{"refresh_token": oldRefresh}); got != http.StatusUnauthorized {
		t.Fatalf("refresh token from before the reset: %d", got)
	}
	if got, _ := a.call("POST", "/api/v1/auth/login", "", map[string]string{"identifier": email, "password": "First-Pass-2026"}); got != http.StatusUnauthorized {
		t.Fatalf("old password after reset: %d", got)
	}
	a.must(http.StatusOK, "POST", "/api/v1/auth/login", "", map[string]string{"identifier": email, "password": "Second-Pass-2026"}, &session)
	a.must(http.StatusOK, "POST", "/api/v1/auth/refresh", "", map[string]string{"refresh_token": session.RefreshToken}, nil)
}

// syncBuffer is a bytes.Buffer safe for the server's background logging
// and the test's reads at the same time.
type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}
