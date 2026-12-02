package settings

import (
	"net/http"
	"strings"

	"github.com/ablearning/api/internal/platform"
)

// Paths that stay open during maintenance: health checks, signing in (so an
// admin can turn maintenance off), the public settings the app reads, the
// payment webhook (a provider must not lose events), and admin routes,
// which already require the ADMIN role.
var maintenanceOpen = []string{
	"/api/v1/health",
	"/api/v1/auth/login",
	"/api/v1/auth/refresh",
	"/api/v1/settings/public",
	"/api/v1/payments/webhook/",
	"/api/v1/admin/",
}

func isMaintenanceOpen(path string) bool {
	for _, p := range maintenanceOpen {
		if path == p || (strings.HasSuffix(p, "/") && strings.HasPrefix(path, p)) {
			return true
		}
	}
	return false
}

var (
	errMaintenance = platform.NewAppError(http.StatusServiceUnavailable, "MAINTENANCE",
		"ระบบปิดปรับปรุงชั่วคราว กรุณาลองใหม่ภายหลัง")
	errRegistrationClosed = platform.NewAppError(http.StatusForbidden, "REGISTRATION_CLOSED",
		"ปิดรับสมัครสมาชิกใหม่ชั่วคราว")
)

// Gate enforces maintenance_mode and allow_registration in front of the
// whole API. During maintenance only admins (a valid ADMIN bearer token)
// and the open paths above get through; everyone else gets 503.
func Gate(svc *Service, verifier platform.TokenVerifier) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			path := r.URL.Path
			if r.Method == http.MethodOptions || !strings.HasPrefix(path, "/api/") {
				next.ServeHTTP(w, r)
				return
			}
			if r.Method == http.MethodPost && path == "/api/v1/auth/register" &&
				!svc.Bool(r.Context(), "allow_registration") {
				platform.WriteError(w, errRegistrationClosed)
				return
			}
			if svc.Bool(r.Context(), "maintenance_mode") && !isMaintenanceOpen(path) && !isAdmin(r, verifier) {
				w.Header().Set("Retry-After", "300")
				platform.WriteError(w, errMaintenance)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

func isAdmin(r *http.Request, verifier platform.TokenVerifier) bool {
	token, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
	if !ok || token == "" {
		return false
	}
	_, role, err := verifier.Verify(token)
	return err == nil && role == "ADMIN"
}

// UploadLimit returns max_upload_mb in bytes, or 0 when unset.
func (s *Service) UploadLimit(r *http.Request) int64 {
	return int64(s.Int(r.Context(), "max_upload_mb")) << 20
}
