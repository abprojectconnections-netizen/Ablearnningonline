package main

import (
	"context"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/ablearning/api/internal/config"
)

func freePort(t *testing.T) string {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	return strconv.Itoa(l.Addr().(*net.TCPAddr).Port)
}

func baseConfig(t *testing.T) config.Config {
	return config.Config{
		Env: "test", Port: freePort(t), JWTSecret: harnessSecret, UploadDir: t.TempDir(),
		MigrationsDir: "../../db/migrations", MaxVideoMB: 10,
		RateLimitRequests: 1000, RateLimitWindowSec: 60,
		PaymentMode: "sandbox", PaymentProvider: "sandbox", PaymentWebhookSecret: "run-test-webhook-secret",
		CORSAllowOrigin: "http://localhost",
	}
}

// Configuration errors stop start-up before the database is touched.
func TestRunRefusesBadConfiguration(t *testing.T) {
	cases := map[string]func(*config.Config){
		"seed in production": func(c *config.Config) { c.Env = "production"; c.SeedDev = true },
		"bad trusted proxy":  func(c *config.Config) { c.TrustedProxies = "not-a-cidr" },
		"unreachable db":     func(c *config.Config) { c.DBDSN = "u:p@tcp(127.0.0.1:1)/none?timeout=1s" },
	}
	for name, mutate := range cases {
		t.Run(name, func(t *testing.T) {
			cfg := baseConfig(t)
			mutate(&cfg)
			ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
			defer cancel()
			if err := run(ctx, cfg); err == nil {
				t.Fatal("run accepted the configuration")
			}
		})
	}
}

func TestBuildHandlerRefusesLiveStripeKey(t *testing.T) {
	cfg := baseConfig(t)
	cfg.PaymentProvider = "stripe"
	cfg.StripeSecretKey = "sk_live_" + strings.Repeat("x", 24)
	cfg.StripeWebhookSecret = "whsec_x"
	if _, err := buildHandler(cfg, nil); err == nil {
		t.Fatal("a live Stripe key was accepted")
	}
}

// TestRunServesAndShutsDownAgainstMySQL starts the real server (migrate,
// seed, listen), checks health, then cancels and expects a clean stop.
func TestRunServesAndShutsDownAgainstMySQL(t *testing.T) {
	dsn := os.Getenv("TEST_DB_DSN")
	if dsn == "" {
		t.Skip("TEST_DB_DSN not set")
	}
	cfg := baseConfig(t)
	cfg.DBDSN = dsn
	cfg.SeedDev = true
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- run(ctx, cfg) }()

	url := "http://127.0.0.1:" + cfg.Port + "/api/v1/health"
	deadline := time.Now().Add(60 * time.Second)
	for {
		resp, err := http.Get(url)
		if err == nil {
			resp.Body.Close()
			if resp.StatusCode == http.StatusOK {
				break
			}
		}
		select {
		case err := <-done:
			t.Fatalf("run exited before serving: %v", err)
		default:
		}
		if time.Now().After(deadline) {
			t.Fatal("server never became healthy")
		}
		time.Sleep(200 * time.Millisecond)
	}

	cancel()
	select {
	case err := <-done:
		if err != nil {
			t.Fatalf("shutdown: %v", err)
		}
	case <-time.After(20 * time.Second):
		t.Fatal("server did not stop after cancel")
	}
	if _, err := http.Get(url); err == nil {
		t.Fatal("server still answers after shutdown")
	}
}
