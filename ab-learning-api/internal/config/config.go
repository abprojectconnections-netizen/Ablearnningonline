// Package config loads runtime configuration from environment variables.
package config

import (
	"fmt"
	"log"
	"os"
	"strconv"
	"strings"
)

type Config struct {
	Env                string // dev | staging | production
	Port               string
	DBDSN              string
	JWTSecret          string
	UploadDir          string
	MaxVideoMB         int64
	MigrationsDir      string
	SeedDev            bool
	CORSAllowOrigin    string
	RateLimitRequests  int
	RateLimitWindowSec int64
	// AuthDelivery selects how OTP / reset codes are delivered. "log" (dev
	// only) prints them to the server log; empty disables the endpoints (501).
	AuthDelivery string
	// PaymentMode must be "sandbox". Live payments are intentionally not
	// implemented; enabling them needs explicit written approval.
	PaymentMode string
	// PaymentWebhookSecret signs/verifies sandbox gateway webhooks.
	PaymentWebhookSecret string
	// PaymentProvider is "sandbox" (no network, default) or "stripe"
	// (Stripe TEST MODE only: live keys are refused).
	PaymentProvider     string
	StripeSecretKey     string
	StripeWebhookSecret string
	StripeSuccessURL    string // {ORDER_CODE} is replaced with the order code
	StripeCancelURL     string
	// TrustedProxies lists reverse-proxy CIDRs whose X-Forwarded-For is
	// believed (rate limiting). Empty: the header is ignored.
	TrustedProxies string
}

func Load() Config {
	env := get("APP_ENV", "dev")
	corsDefault := "http://localhost:3000"
	dsnDefault := "root:@tcp(127.0.0.1:3306)/ablearning?charset=utf8mb4&parseTime=true&loc=UTC"
	if env == "staging" || env == "production" {
		corsDefault = ""
		dsnDefault = ""
	}
	c := Config{
		Env:                  env,
		Port:                 get("PORT", "8080"),
		DBDSN:                get("DB_DSN", dsnDefault),
		JWTSecret:            os.Getenv("JWT_SECRET"),
		UploadDir:            get("UPLOAD_DIR", "./uploads"),
		MaxVideoMB:           getInt("MAX_VIDEO_MB", 500),
		MigrationsDir:        get("MIGRATIONS_DIR", "db/migrations"),
		SeedDev:              get("SEED_DEV", "false") == "true",
		CORSAllowOrigin:      get("CORS_ALLOW_ORIGIN", corsDefault),
		RateLimitRequests:    int(getInt("RATE_LIMIT_REQUESTS", 120)),
		RateLimitWindowSec:   getInt("RATE_LIMIT_WINDOW_SECONDS", 60),
		AuthDelivery:         get("AUTH_DELIVERY", ""),
		PaymentMode:          get("PAYMENT_MODE", "sandbox"),
		PaymentWebhookSecret: os.Getenv("PAYMENT_WEBHOOK_SECRET"),
		PaymentProvider:      get("PAYMENT_PROVIDER", "sandbox"),
		StripeSecretKey:      os.Getenv("STRIPE_SECRET_KEY"),
		StripeWebhookSecret:  os.Getenv("STRIPE_WEBHOOK_SECRET"),
		TrustedProxies:       os.Getenv("TRUSTED_PROXIES"),
	}
	// Flutter web uses hash routes: return the buyer to the Learn tab.
	c.StripeSuccessURL = get("STRIPE_SUCCESS_URL", c.CORSAllowOrigin+"/#/learn?order={ORDER_CODE}")
	c.StripeCancelURL = get("STRIPE_CANCEL_URL", c.CORSAllowOrigin+"/#/home?order={ORDER_CODE}")
	if c.PaymentWebhookSecret == "" && c.Env != "production" && c.Env != "staging" {
		c.PaymentWebhookSecret = "dev-only-insecure-webhook-secret"
	}
	if c.JWTSecret == "" {
		if c.Env == "production" || c.Env == "staging" {
			log.Fatal("JWT_SECRET must be set when APP_ENV is staging or production")
		}
		log.Println("WARNING: JWT_SECRET not set — using an insecure development secret")
		c.JWTSecret = "dev-only-insecure-secret-change-me"
	}
	if err := c.Validate(); err != nil {
		log.Fatal(err)
	}
	return c
}

func (c Config) Validate() error {
	if c.MaxVideoMB <= 0 {
		return fmt.Errorf("MAX_VIDEO_MB must be positive")
	}
	if c.RateLimitRequests <= 0 || c.RateLimitWindowSec <= 0 {
		return fmt.Errorf("rate limit requests and window must be positive")
	}
	if c.PaymentMode != "sandbox" {
		return fmt.Errorf("PAYMENT_MODE=%q is not supported: only sandbox payments are enabled until live mode is explicitly authorised", c.PaymentMode)
	}
	switch c.PaymentProvider {
	case "", "sandbox":
	case "stripe":
		if !strings.HasPrefix(c.StripeSecretKey, "sk_test_") && !strings.HasPrefix(c.StripeSecretKey, "rk_test_") {
			return fmt.Errorf("PAYMENT_PROVIDER=stripe needs a Stripe TEST key (sk_test_/rk_test_) in STRIPE_SECRET_KEY: live keys are refused until live mode is explicitly authorised")
		}
		if !strings.HasPrefix(c.StripeWebhookSecret, "whsec_") {
			return fmt.Errorf("PAYMENT_PROVIDER=stripe needs STRIPE_WEBHOOK_SECRET (whsec_...)")
		}
	default:
		return fmt.Errorf("PAYMENT_PROVIDER=%q is not supported (sandbox or stripe)", c.PaymentProvider)
	}
	if c.Env != "staging" && c.Env != "production" {
		return nil
	}
	if c.PaymentProvider != "stripe" && len(c.PaymentWebhookSecret) < 32 {
		return fmt.Errorf("PAYMENT_WEBHOOK_SECRET must contain at least 32 characters in staging and production")
	}
	if len(c.JWTSecret) < 32 {
		return fmt.Errorf("JWT_SECRET must contain at least 32 characters in staging and production")
	}
	if c.DBDSN == "" {
		return fmt.Errorf("DB_DSN must be set in staging and production")
	}
	if c.AuthDelivery == "log" {
		return fmt.Errorf("AUTH_DELIVERY=log is for development only and must not be used in staging or production")
	}
	if c.SeedDev {
		return fmt.Errorf("SEED_DEV must be disabled in staging and production")
	}
	if c.CORSAllowOrigin == "" || c.CORSAllowOrigin == "*" {
		return fmt.Errorf("CORS_ALLOW_ORIGIN must be an explicit origin in staging and production")
	}
	return nil
}

func get(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func getInt(k string, def int64) int64 {
	if v := os.Getenv(k); v != "" {
		if n, err := strconv.ParseInt(v, 10, 64); err == nil {
			return n
		}
	}
	return def
}
