package platform

import (
	"fmt"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

type rateWindow struct {
	start time.Time
	count int
}

type clientLimiter struct {
	mu      sync.Mutex
	clients map[string]rateWindow
	limit   int
	window  time.Duration
}

func RateLimit(limit int, window time.Duration) func(http.Handler) http.Handler {
	limiter := &clientLimiter{
		clients: make(map[string]rateWindow),
		limit:   limit,
		window:  window,
	}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if !limiter.allow(clientIP(r), time.Now()) {
				WriteError(w, NewAppError(http.StatusTooManyRequests, "RATE_LIMITED", "Too many requests. Please try again later."))
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

func (l *clientLimiter) allow(ip string, now time.Time) bool {
	l.mu.Lock()
	defer l.mu.Unlock()

	if len(l.clients) > 10000 {
		for key, entry := range l.clients {
			if now.Sub(entry.start) >= l.window {
				delete(l.clients, key)
			}
		}
	}
	entry := l.clients[ip]
	if now.Sub(entry.start) >= l.window {
		entry = rateWindow{start: now}
	}
	if entry.count >= l.limit {
		return false
	}
	entry.count++
	l.clients[ip] = entry
	return true
}

// trustedProxies holds the networks of reverse proxies (e.g. the nginx in
// front of the API) whose X-Forwarded-For header is believed. Empty by
// default: the header is then ignored, so clients cannot spoof their IP to
// dodge rate limits.
var (
	trustedMu      sync.RWMutex
	trustedProxies []*net.IPNet
)

// SetTrustedProxies parses a comma-separated list of CIDRs or single IPs
// (TRUSTED_PROXIES). An empty string trusts no proxy.
func SetTrustedProxies(list string) error {
	var nets []*net.IPNet
	for _, part := range strings.Split(list, ",") {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		if !strings.Contains(part, "/") {
			ip := net.ParseIP(part)
			if ip == nil {
				return fmt.Errorf("TRUSTED_PROXIES: %q is not an IP or CIDR", part)
			}
			bits := 32
			if ip.To4() == nil {
				bits = 128
			}
			part = fmt.Sprintf("%s/%d", part, bits)
		}
		_, n, err := net.ParseCIDR(part)
		if err != nil {
			return fmt.Errorf("TRUSTED_PROXIES: %q is not an IP or CIDR", part)
		}
		nets = append(nets, n)
	}
	trustedMu.Lock()
	trustedProxies = nets
	trustedMu.Unlock()
	return nil
}

func isTrustedProxy(ip net.IP) bool {
	trustedMu.RLock()
	defer trustedMu.RUnlock()
	for _, n := range trustedProxies {
		if n.Contains(ip) {
			return true
		}
	}
	return false
}

// clientIP returns the caller's address. When the direct peer is a trusted
// proxy, X-Forwarded-For is read from the right, skipping trusted hops, and
// the first untrusted address is used (the left part can be forged).
func clientIP(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = strings.TrimSpace(r.RemoteAddr)
	}
	peer := net.ParseIP(host)
	if peer == nil || !isTrustedProxy(peer) {
		return host
	}
	hops := strings.Split(strings.Join(r.Header.Values("X-Forwarded-For"), ","), ",")
	for i := len(hops) - 1; i >= 0; i-- {
		ip := net.ParseIP(strings.TrimSpace(hops[i]))
		if ip == nil {
			break
		}
		if !isTrustedProxy(ip) {
			return ip.String()
		}
	}
	return host
}

// RateLimitByUser limits each signed-in user separately. It must run inside
// RequireAuth so the user id is in the context; anonymous calls fall back to
// the client IP.
func RateLimitByUser(limit int, window time.Duration) func(http.Handler) http.Handler {
	limiter := &clientLimiter{
		clients: make(map[string]rateWindow),
		limit:   limit,
		window:  window,
	}
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			key := "ip:" + clientIP(r)
			if id, ok := UserIDFromContext(r.Context()); ok {
				key = "user:" + strconv.FormatInt(id, 10)
			}
			if !limiter.allow(key, time.Now()) {
				WriteError(w, NewAppError(http.StatusTooManyRequests, "RATE_LIMITED", "You are doing that too often. Please wait a moment."))
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}
