package platform

import (
	"net/http/httptest"
	"testing"
)

func TestClientIP(t *testing.T) {
	t.Cleanup(func() { _ = SetTrustedProxies("") })

	cases := []struct {
		name, trusted, remote, xff, want string
	}{
		{"no proxy trusted ignores header", "", "203.0.113.9:5000", "1.2.3.4", "203.0.113.9"},
		{"untrusted peer ignores header", "172.16.0.0/12", "203.0.113.9:5000", "1.2.3.4", "203.0.113.9"},
		{"trusted proxy uses client", "172.16.0.0/12", "172.18.0.5:5000", "198.51.100.7", "198.51.100.7"},
		{"forged left part is skipped", "172.16.0.0/12", "172.18.0.5:5000", "6.6.6.6, 198.51.100.7", "198.51.100.7"},
		{"trusted hops skipped", "172.16.0.0/12,10.0.0.1", "172.18.0.5:5000", "198.51.100.7, 10.0.0.1", "198.51.100.7"},
		{"garbage falls back to peer", "172.16.0.0/12", "172.18.0.5:5000", "not-an-ip", "172.18.0.5"},
		{"no header falls back to peer", "172.16.0.0/12", "172.18.0.5:5000", "", "172.18.0.5"},
		{"ipv6 single address", "::1", "[::1]:5000", "2001:db8::1", "2001:db8::1"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if err := SetTrustedProxies(c.trusted); err != nil {
				t.Fatal(err)
			}
			r := httptest.NewRequest("GET", "/", nil)
			r.RemoteAddr = c.remote
			if c.xff != "" {
				r.Header.Set("X-Forwarded-For", c.xff)
			}
			if got := clientIP(r); got != c.want {
				t.Fatalf("clientIP = %q, want %q", got, c.want)
			}
		})
	}
}

func TestSetTrustedProxiesRejectsGarbage(t *testing.T) {
	t.Cleanup(func() { _ = SetTrustedProxies("") })
	for _, bad := range []string{"nope", "10.0.0.0/99", "1.2.3"} {
		if err := SetTrustedProxies(bad); err == nil {
			t.Errorf("SetTrustedProxies(%q) accepted", bad)
		}
	}
}
