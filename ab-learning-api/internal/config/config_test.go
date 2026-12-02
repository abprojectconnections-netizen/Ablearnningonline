package config

import "testing"

func TestValidateRequiresProductionSecretsAndOrigins(t *testing.T) {
	valid := Config{
		Env:                  "production",
		DBDSN:                "app:secret@tcp(db:3306)/ablearning?parseTime=true",
		JWTSecret:            "01234567890123456789012345678901",
		CORSAllowOrigin:      "https://app.example.com",
		MaxVideoMB:           500,
		RateLimitRequests:    120,
		RateLimitWindowSec:   60,
		PaymentMode:          "sandbox",
		PaymentWebhookSecret: "abcdefghijklmnopqrstuvwxyz012345",
	}
	if err := valid.Validate(); err != nil {
		t.Fatalf("valid production config rejected: %v", err)
	}

	tests := []struct {
		name   string
		update func(*Config)
	}{
		{"short JWT secret", func(c *Config) { c.JWTSecret = "short" }},
		{"missing database DSN", func(c *Config) { c.DBDSN = "" }},
		{"seed data enabled", func(c *Config) { c.SeedDev = true }},
		{"wildcard CORS", func(c *Config) { c.CORSAllowOrigin = "*" }},
		{"missing CORS origin", func(c *Config) { c.CORSAllowOrigin = "" }},
		{"dev-only code delivery", func(c *Config) { c.AuthDelivery = "log" }},
		{"live payments not authorised", func(c *Config) { c.PaymentMode = "live" }},
		{"short webhook secret", func(c *Config) { c.PaymentWebhookSecret = "short" }},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			config := valid
			test.update(&config)
			if err := config.Validate(); err == nil {
				t.Fatal("expected invalid production config to be rejected")
			}
		})
	}
}

func TestValidateStripeTestModeOnly(t *testing.T) {
	base := Config{
		Env: "dev", MaxVideoMB: 500, RateLimitRequests: 1, RateLimitWindowSec: 1,
		PaymentMode: "sandbox", PaymentProvider: "stripe",
		StripeSecretKey: "sk_test_123", StripeWebhookSecret: "whsec_123",
	}
	if err := base.Validate(); err != nil {
		t.Fatalf("stripe test key rejected: %v", err)
	}
	for name, update := range map[string]func(*Config){
		"live secret key":     func(c *Config) { c.StripeSecretKey = "sk_live_123" },
		"live restricted key": func(c *Config) { c.StripeSecretKey = "rk_live_123" },
		"missing key":         func(c *Config) { c.StripeSecretKey = "" },
		"bad webhook secret":  func(c *Config) { c.StripeWebhookSecret = "secret" },
		"unknown provider":    func(c *Config) { c.PaymentProvider = "paypal" },
	} {
		c := base
		update(&c)
		if c.Validate() == nil {
			t.Errorf("%s: expected an error", name)
		}
	}
}
