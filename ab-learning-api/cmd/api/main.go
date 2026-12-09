package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/ablearning/api/internal/admin"
	"github.com/ablearning/api/internal/auth"
	"github.com/ablearning/api/internal/career"
	"github.com/ablearning/api/internal/certificate"
	"github.com/ablearning/api/internal/community"
	"github.com/ablearning/api/internal/config"
	"github.com/ablearning/api/internal/corporate"
	"github.com/ablearning/api/internal/courses"
	"github.com/ablearning/api/internal/database"
	"github.com/ablearning/api/internal/employer"
	"github.com/ablearning/api/internal/home"
	"github.com/ablearning/api/internal/httpx"
	"github.com/ablearning/api/internal/instructor"
	"github.com/ablearning/api/internal/jobs"
	"github.com/ablearning/api/internal/learning"
	"github.com/ablearning/api/internal/live"
	"github.com/ablearning/api/internal/middleware"
	"github.com/ablearning/api/internal/notifications"
	"github.com/ablearning/api/internal/payments"
	"github.com/ablearning/api/internal/payouts"
	"github.com/ablearning/api/internal/platform"
	"github.com/ablearning/api/internal/portfolio"
	"github.com/ablearning/api/internal/quiz"
	"github.com/ablearning/api/internal/reviews"
	"github.com/ablearning/api/internal/security"
	"github.com/ablearning/api/internal/settings"
	"github.com/ablearning/api/internal/talent"
	"github.com/ablearning/api/internal/tutor"
	"github.com/ablearning/api/internal/wallet"
)

type accessTokenVerifier struct {
	secret string
}

func (v accessTokenVerifier) Verify(token string) (int64, string, error) {
	claims, err := security.ParseToken(v.secret, token, "access")
	return claims.Sub, claims.Role, err
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	if err := run(ctx, config.Load()); err != nil {
		log.Fatal(err)
	}
}

// run migrates, optionally seeds, serves until ctx is cancelled, then shuts
// down gracefully. Split from main so start-up and shutdown are tested.
func run(ctx context.Context, cfg config.Config) error {
	if err := platform.SetTrustedProxies(cfg.TrustedProxies); err != nil {
		return err
	}
	if cfg.SeedDev && cfg.Env == "production" {
		return errors.New("SEED_DEV must not be enabled in production")
	}
	if err := database.Migrate(cfg.DBDSN, cfg.MigrationsDir); err != nil {
		return fmt.Errorf("migrate: %w", err)
	}
	db, err := database.Open(cfg.DBDSN)
	if err != nil {
		return fmt.Errorf("database: %w", err)
	}
	defer db.Close()

	if cfg.SeedDev {
		if err := database.SeedDev(db); err != nil {
			return fmt.Errorf("seed: %w", err)
		}
		if err := database.SeedDevQuizzes(db); err != nil {
			return fmt.Errorf("seed quizzes: %w", err)
		}
		if err := database.SeedDevCareerPaths(db); err != nil {
			return fmt.Errorf("seed career paths: %w", err)
		}
	}

	handler, err := buildHandler(cfg, db)
	if err != nil {
		return err
	}
	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           handler,
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       0, // large video uploads
		IdleTimeout:       60 * time.Second,
	}

	serveErr := make(chan error, 1)
	go func() {
		log.Printf("AB LEARNING API listening on :%s (env=%s)", cfg.Port, cfg.Env)
		serveErr <- srv.ListenAndServe()
	}()

	select {
	case err := <-serveErr:
		if errors.Is(err, http.ErrServerClosed) {
			return nil
		}
		return fmt.Errorf("serve: %w", err)
	case <-ctx.Done():
	}
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutdownCtx); err != nil {
		return fmt.Errorf("shutdown: %w", err)
	}
	log.Println("AB LEARNING API stopped")
	return nil
}

// paymentProvider picks the gateway adapter. Both are test-only: the
// sandbox makes no network calls and Stripe is refused unless its key is a
// test-mode key (checked in config.Validate and again here).
func paymentProvider(cfg config.Config) (payments.Provider, error) {
	if cfg.PaymentProvider != "stripe" {
		return payments.NewSandboxProvider(cfg.PaymentWebhookSecret), nil
	}
	p, err := payments.NewStripeProvider(payments.StripeConfig{
		SecretKey: cfg.StripeSecretKey, WebhookSecret: cfg.StripeWebhookSecret,
		SuccessURL: cfg.StripeSuccessURL, CancelURL: cfg.StripeCancelURL,
	})
	if err != nil {
		return nil, fmt.Errorf("payments: %w", err)
	}
	log.Println("payments: Stripe TEST MODE")
	return p, nil
}

// buildHandler wires every module onto one mux behind the shared middleware
// (CORS, rate limit, maintenance/registration gate). Tests build the same
// handler to check permissions end to end.
func buildHandler(cfg config.Config, db *sql.DB) (http.Handler, error) {
	mux := http.NewServeMux()
	guard := middleware.Guard{Secret: cfg.JWTSecret}
	protected := platform.RequireAuth(accessTokenVerifier{secret: cfg.JWTSecret})
	learningRepo := learning.NewRepository(db)
	certificateRepo := certificate.NewSQLRepository(db)

	mux.HandleFunc("GET /api/v1/health", func(w http.ResponseWriter, r *http.Request) {
		if err := db.PingContext(r.Context()); err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "database unavailable")
			return
		}
		httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})

	authSvc := auth.NewService(auth.NewRepository(db), cfg.JWTSecret)
	switch cfg.AuthDelivery {
	case "log":
		authSvc.WithNotifier(auth.LogNotifier{})
	case "smtp":
		n, err := auth.NewSMTPNotifier(auth.SMTPConfig{
			Host: cfg.SMTPHost, Port: cfg.SMTPPort, Username: cfg.SMTPUsername, Password: cfg.SMTPPassword,
			From: cfg.SMTPFrom, PublicURL: cfg.AppPublicURL, RequireTLS: cfg.SMTPRequireTLS,
		})
		if err != nil {
			return nil, err
		}
		authSvc.WithNotifier(n)
		log.Printf("auth: e-mail delivery via SMTP %s:%d", cfg.SMTPHost, cfg.SMTPPort)
	}
	auth.Register(mux, guard, authSvc)
	courses.Register(mux, courses.NewService(courses.NewRepository(db)))
	home.NewHandler(home.NewService(home.NewRepository(db))).RegisterRoutes(mux, protected)
	tutor.NewHandler(tutor.NewService(tutor.NewRepository(db))).RegisterRoutes(mux, protected)
	settingsSvc := settings.NewService(settings.NewRepository(db))
	learningSvc := learning.NewService(learningRepo, learningRepo, certificateRepo).
		WithWatchRule(learningRepo, func(ctx context.Context) int { return settingsSvc.Int(ctx, "video_min_watch_pct") })
	learning.NewHandler(learningSvc).RegisterRoutes(mux, protected)
	quiz.NewHandler(quiz.NewService(quiz.NewRepository(db), learningRepo).WithLessonCompleter(learningSvc)).RegisterRoutes(mux, protected)
	certificate.NewHTTPHandler(certificateRepo).RegisterRoutes(mux, protected)
	notifications.NewHandler(notifications.NewService(notifications.NewRepository(db))).RegisterRoutes(mux, protected)
	reviews.NewHandler(reviews.NewService(reviews.NewRepository(db))).RegisterRoutes(mux, protected)
	wallet.NewHandler(wallet.NewService(wallet.NewRepository(db), cfg.PaymentMode == "sandbox")).RegisterRoutes(mux, protected)
	community.NewHandler(community.NewService(community.NewRepository(db))).RegisterRoutes(mux, protected)
	live.NewHandler(live.NewService(live.NewRepository(db))).RegisterRoutes(mux, protected)
	portfolio.NewHandler(portfolio.NewService(portfolio.NewRepository(db))).RegisterRoutes(mux, protected)
	jobs.NewHandler(jobs.NewService(jobs.NewRepository(db))).RegisterRoutes(mux, protected)
	career.NewHandler(career.NewService(career.NewRepository(db))).RegisterRoutes(mux, protected)
	talent.NewHandler(talent.NewService(talent.NewRepository(db))).RegisterRoutes(mux, protected)
	settings.NewHandler(settingsSvc).RegisterRoutes(mux, protected)
	payouts.NewHandler(payouts.NewService(payouts.NewRepository(db), func(ctx context.Context) int {
		return settingsSvc.Int(ctx, "platform_fee_percent")
	})).RegisterRoutes(mux, protected)
	provider, err := paymentProvider(cfg)
	if err != nil {
		return nil, err
	}
	paymentsSvc := payments.NewService(payments.NewRepository(db), provider)
	payments.NewHandler(paymentsSvc).RegisterRoutes(mux, protected)
	instructor.Register(mux, guard, instructor.NewService(instructor.NewRepository(db)), instructor.Uploader{
		Dir: cfg.UploadDir, MaxVideo: cfg.MaxVideoMB << 20, MaxImage: 5 << 20, Limit: settingsSvc.UploadLimit,
	})
	admin.Register(mux, guard, admin.NewService(admin.NewRepository(db), paymentsSvc))
	corporate.Register(mux, guard, corporate.NewService(corporate.NewRepository(db)))
	employer.Register(mux, guard, db)

	// Uploaded media (Phase 3 local storage; Phase 4 moves to a video CDN).
	_ = os.MkdirAll(cfg.UploadDir, 0o750)
	mux.Handle("GET /uploads/", http.StripPrefix("/uploads/",
		http.FileServer(instructor.NoListFS{FS: http.Dir(cfg.UploadDir)})))

	return middleware.Common(cfg.CORSAllowOrigin, platform.RateLimit(cfg.RateLimitRequests, time.Duration(cfg.RateLimitWindowSec)*time.Second)(
		settings.Gate(settingsSvc, accessTokenVerifier{secret: cfg.JWTSecret})(mux))), nil
}
