package config

import (
	"strings"
	"testing"
)

func TestLoadDevDefaults(t *testing.T) {
	for _, k := range []string{"APP_ENV", "PORT", "DB_DSN", "JWT_SECRET", "CORS_ALLOW_ORIGIN", "MAX_VIDEO_MB",
		"PAYMENT_WEBHOOK_SECRET", "STRIPE_SUCCESS_URL", "TRUSTED_PROXIES", "SEED_DEV"} {
		t.Setenv(k, "")
	}
	c := Load()
	if c.Env != "dev" || c.Port != "8080" || c.MaxVideoMB != 500 {
		t.Fatalf("defaults = %+v", c)
	}
	if c.JWTSecret == "" || c.PaymentWebhookSecret == "" {
		t.Fatal("dev must fall back to development secrets")
	}
	if c.CORSAllowOrigin != "http://localhost:3000" || !strings.Contains(c.DBDSN, "127.0.0.1") {
		t.Fatalf("dev origin/DSN = %q / %q", c.CORSAllowOrigin, c.DBDSN)
	}
	if c.StripeSuccessURL != "http://localhost:3000/#/learn?order={ORDER_CODE}" {
		t.Fatalf("success URL = %q", c.StripeSuccessURL)
	}
}

func TestLoadStagingFromEnvironment(t *testing.T) {
	t.Setenv("APP_ENV", "staging")
	t.Setenv("DB_DSN", "u:p@tcp(mysql:3306)/ab_learning")
	t.Setenv("JWT_SECRET", strings.Repeat("j", 32))
	t.Setenv("PAYMENT_WEBHOOK_SECRET", strings.Repeat("w", 32))
	t.Setenv("CORS_ALLOW_ORIGIN", "https://staging.example.com")
	t.Setenv("MAX_VIDEO_MB", "250")
	t.Setenv("RATE_LIMIT_REQUESTS", "not-a-number") // ignored: default kept
	t.Setenv("TRUSTED_PROXIES", "172.28.0.0/24")
	t.Setenv("SEED_DEV", "false")
	t.Setenv("AUTH_DELIVERY", "")
	c := Load()
	if c.Env != "staging" || c.MaxVideoMB != 250 || c.RateLimitRequests != 120 {
		t.Fatalf("loaded = %+v", c)
	}
	if c.TrustedProxies != "172.28.0.0/24" {
		t.Fatalf("TrustedProxies = %q", c.TrustedProxies)
	}
	if c.StripeCancelURL != "https://staging.example.com/#/home?order={ORDER_CODE}" {
		t.Fatalf("cancel URL = %q", c.StripeCancelURL)
	}
}

func TestValidateRejectsBadNumbersAndProviders(t *testing.T) {
	ok := Config{Env: "dev", MaxVideoMB: 1, RateLimitRequests: 1, RateLimitWindowSec: 1, PaymentMode: "sandbox"}
	if err := ok.Validate(); err != nil {
		t.Fatalf("valid dev config rejected: %v", err)
	}
	bad := []func(*Config){
		func(c *Config) { c.MaxVideoMB = 0 },
		func(c *Config) { c.RateLimitRequests = 0 },
		func(c *Config) { c.RateLimitWindowSec = 0 },
		func(c *Config) { c.PaymentMode = "live" },
		func(c *Config) { c.PaymentProvider = "paypal" },
	}
	for i, mutate := range bad {
		c := ok
		mutate(&c)
		if err := c.Validate(); err == nil {
			t.Errorf("case %d accepted: %+v", i, c)
		}
	}
}

func TestValidateAuthDelivery(t *testing.T) {
	base := Config{Env: "dev", MaxVideoMB: 1, RateLimitRequests: 1, RateLimitWindowSec: 1, PaymentMode: "sandbox"}
	cases := []struct {
		name string
		edit func(*Config)
		ok   bool
	}{
		{"disabled", func(c *Config) {}, true},
		{"dev log", func(c *Config) { c.AuthDelivery = "log" }, true},
		{"smtp to mailpit", func(c *Config) { c.AuthDelivery = "smtp"; c.SMTPHost = "mailpit" }, true},
		{"smtp without host", func(c *Config) { c.AuthDelivery = "smtp" }, false},
		{"unknown", func(c *Config) { c.AuthDelivery = "pigeon" }, false},
		{"production plain smtp", func(c *Config) { c.Env = "production"; c.AuthDelivery = "smtp"; c.SMTPHost = "mailpit" }, false},
	}
	for _, tc := range cases {
		c := base
		tc.edit(&c)
		if err := c.Validate(); (err == nil) != tc.ok {
			t.Errorf("%s: err = %v, want ok=%v", tc.name, err, tc.ok)
		}
	}
}

func TestLoadSMTPSettings(t *testing.T) {
	t.Setenv("APP_ENV", "dev")
	t.Setenv("AUTH_DELIVERY", "smtp")
	t.Setenv("SMTP_HOST", "mailpit")
	t.Setenv("SMTP_PORT", "1025")
	t.Setenv("CORS_ALLOW_ORIGIN", "http://localhost:56901")
	t.Setenv("APP_PUBLIC_URL", "")
	c := Load()
	if c.SMTPHost != "mailpit" || c.SMTPPort != 1025 || c.AppPublicURL != "http://localhost:56901" || c.SMTPFrom == "" {
		t.Fatalf("smtp settings = %+v", c)
	}
}
