package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	fbAuth "github.com/brunoamaral507/file-browser-sync/server/auth"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// jsonAuthStorage sets up a store authenticated via JSONAuth with the given
// users (username -> password), so /login exercises the real password-check
// path the rate limiter guards.
func jsonAuthStorage(t *testing.T, creds map[string]string) (*storage.Storage, *settings.Server) {
	t.Helper()

	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatalf("failed to open db: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })

	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatalf("failed to get storage: %v", err)
	}

	for username, password := range creds {
		hash, err := users.HashPwd(password)
		if err != nil {
			t.Fatalf("failed to hash password: %v", err)
		}
		if err := st.Users.Save(&users.User{Username: username, Password: hash}); err != nil {
			t.Fatalf("failed to save user %q: %v", username, err)
		}
	}
	if err := st.Settings.Save(&settings.Settings{
		Key:                   []byte("test-signing-key"),
		AuthMethod:            fbAuth.MethodJSONAuth,
		MinimumPasswordLength: 1,
	}); err != nil {
		t.Fatalf("failed to save settings: %v", err)
	}
	if err := st.Auth.Save(&fbAuth.JSONAuth{}); err != nil {
		t.Fatalf("failed to save auther: %v", err)
	}

	return st, &settings.Server{}
}

func TestLoginRateLimitLocksOutAfterRepeatedFailures(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	loginRoute := handle(loginRateLimited(loginHandler(DefaultTokenExpirationTime)), "", st, server)

	attempt := func(username, password, remoteAddr string) *httptest.ResponseRecorder {
		body := `{"username":"` + username + `","password":"` + password + `"}`
		req, _ := http.NewRequest(http.MethodPost, "/login", strings.NewReader(body))
		req.RemoteAddr = remoteAddr + ":54321"
		rec := httptest.NewRecorder()
		loginRoute.ServeHTTP(rec, req)
		return rec
	}

	const attackerIP = "203.0.113.10"

	for i := 0; i < loginRateLimitMaxAttempts+1; i++ {
		if rec := attempt("alice", "wrong-password", attackerIP); rec.Code != http.StatusForbidden {
			t.Fatalf("attempt %d: expected 403 (wrong password), got %d body=%q", i+1, rec.Code, rec.Body.String())
		}
	}

	rec := attempt("alice", "wrong-password", attackerIP)
	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("VULNERABLE: expected 429 after repeated failures, got %d body=%q", rec.Code, rec.Body.String())
	}
	if rec.Header().Get("Retry-After") == "" {
		t.Errorf("expected Retry-After header on 429 response")
	}

	// Even the correct password must not bypass the lockout window once
	// tripped: otherwise a lucky guess mid-lockout would defeat the whole
	// point of the delay, and an attacker could still confirm the password.
	if rec := attempt("alice", "correct-horse-battery", attackerIP); rec.Code != http.StatusTooManyRequests {
		t.Fatalf("expected lockout to also block the correct password, got %d", rec.Code)
	}
}

func TestLoginRateLimitIsPerKeyNotGlobal(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{
		"bob":   "correct-horse-battery",
		"carol": "another-correct-password",
	})
	loginRoute := handle(loginRateLimited(loginHandler(DefaultTokenExpirationTime)), "", st, server)

	attempt := func(username, password, remoteAddr string) *httptest.ResponseRecorder {
		body := `{"username":"` + username + `","password":"` + password + `"}`
		req, _ := http.NewRequest(http.MethodPost, "/login", strings.NewReader(body))
		req.RemoteAddr = remoteAddr + ":54321"
		rec := httptest.NewRecorder()
		loginRoute.ServeHTTP(rec, req)
		return rec
	}

	const bobIP = "203.0.113.20"
	const carolIP = "203.0.113.21"

	for i := 0; i < loginRateLimitMaxAttempts+1; i++ {
		attempt("bob", "wrong-password", bobIP)
	}
	if rec := attempt("bob", "wrong-password", bobIP); rec.Code != http.StatusTooManyRequests {
		t.Fatalf("expected bob@%s to be locked out, got %d", bobIP, rec.Code)
	}

	// A different account logging in from a different IP shares no key with
	// bob's lockout (neither "ip:bobIP" nor "user:bob"), so it must succeed.
	if rec := attempt("carol", "another-correct-password", carolIP); rec.Code != http.StatusOK {
		t.Fatalf("expected unrelated user/IP to log in successfully, got %d body=%q", rec.Code, rec.Body.String())
	}
}

// VULNERABLE regression this guards against: realip.FromRequest believed
// X-Forwarded-For from anyone, so an attacker sending a fresh fake address
// with every attempt never filled a per-IP bucket.
func TestClientIPIgnoresForwardedHeadersFromUntrustedPeer(t *testing.T) {
	req, _ := http.NewRequest(http.MethodGet, "/", nil)
	req.RemoteAddr = "203.0.113.50:1234"
	req.Header.Set("X-Forwarded-For", "198.51.100.1")
	req.Header.Set("X-Real-Ip", "198.51.100.2")

	if got := clientIP(req, &settings.Server{}); got != "203.0.113.50" {
		t.Fatalf("VULNERABLE: no trusted proxies configured, expected the TCP peer, got %q", got)
	}
	if got := clientIP(req, &settings.Server{TrustedProxies: "10.0.0.0/8"}); got != "203.0.113.50" {
		t.Fatalf("VULNERABLE: peer is not a trusted proxy, expected the TCP peer, got %q", got)
	}
}

func TestClientIPBehindTrustedProxy(t *testing.T) {
	server := &settings.Server{TrustedProxies: "10.0.0.0/8, 192.168.1.5"}

	req, _ := http.NewRequest(http.MethodGet, "/", nil)
	req.RemoteAddr = "10.1.2.3:1234"
	// The left-most entry is whatever the client claimed; the right-most
	// untrusted hop is the address our own proxy actually saw.
	req.Header.Set("X-Forwarded-For", "1.1.1.1, 198.51.100.7, 192.168.1.5")
	if got := clientIP(req, server); got != "198.51.100.7" {
		t.Fatalf("expected the right-most untrusted hop, got %q", got)
	}

	req.Header.Del("X-Forwarded-For")
	req.Header.Set("X-Real-Ip", "198.51.100.9")
	if got := clientIP(req, server); got != "198.51.100.9" {
		t.Fatalf("expected X-Real-Ip from a trusted proxy, got %q", got)
	}

	req.Header.Del("X-Real-Ip")
	if got := clientIP(req, server); got != "10.1.2.3" {
		t.Fatalf("expected the peer when the proxy sent no header, got %q", got)
	}
}

func TestLoginRateLimitCannotBeDodgedWithForwardedFor(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{})
	loginRoute := handle(loginRateLimited(loginHandler(DefaultTokenExpirationTime)), "", st, server)

	// No username in the body, so only the IP bucket can stop this.
	attempt := func(i int) int {
		req, _ := http.NewRequest(http.MethodPost, "/login", strings.NewReader(`{"password":"x"}`))
		req.RemoteAddr = "203.0.113.60:1234"
		req.Header.Set("X-Forwarded-For", "198.51.100."+strconv.Itoa(i))
		rec := httptest.NewRecorder()
		loginRoute.ServeHTTP(rec, req)
		return rec.Code
	}

	for i := 0; i < loginRateLimitMaxAttempts+1; i++ {
		attempt(i)
	}
	if code := attempt(99); code != http.StatusTooManyRequests {
		t.Fatalf("VULNERABLE: rotating X-Forwarded-For dodged the IP limit, got %d", code)
	}
}

func TestLoginAttemptTrackerPrunesExpiredKeys(t *testing.T) {
	tr := &loginAttemptTracker{byKey: make(map[string]*loginAttemptState)}
	old := time.Now().Add(-2 * loginRateLimitWindow)
	tr.byKey["ip:stale"] = &loginAttemptState{windowStart: old, failures: 3}
	tr.byKey["ip:locked"] = &loginAttemptState{windowStart: old, failures: 9, lockedUntil: time.Now().Add(time.Minute)}

	tr.recordFailure("ip:fresh")

	if _, ok := tr.byKey["ip:stale"]; ok {
		t.Error("expected an expired, unlocked key to be pruned")
	}
	if _, ok := tr.byKey["ip:locked"]; !ok {
		t.Error("a key still locked out must survive pruning")
	}
	if _, ok := tr.byKey["ip:fresh"]; !ok {
		t.Error("the key just recorded must be kept")
	}
}

func TestGuessRateLimitedShareCountsOnlySubmittedPasswords(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{})
	unauthorized := func(_ http.ResponseWriter, _ *http.Request, _ *data) (int, error) {
		return http.StatusUnauthorized, nil
	}
	route := handle(guessRateLimited("share", shareHashKey, shareGuessFailed, unauthorized), "/api/public/share/", st, server)

	attempt := func(ip, hash, password string) int {
		req, _ := http.NewRequest(http.MethodGet, "/api/public/share/"+hash, nil)
		req.RemoteAddr = ip + ":1234"
		if password != "" {
			req.Header.Set("X-SHARE-PASSWORD", password)
		}
		rec := httptest.NewRecorder()
		route.ServeHTTP(rec, req)
		return rec.Code
	}

	// Opening a protected share without a password is not a guess.
	for i := 0; i < loginRateLimitMaxAttempts+3; i++ {
		if code := attempt("203.0.113.70", "visitHash", ""); code != http.StatusUnauthorized {
			t.Fatalf("visit %d without a password got %d, want 401", i+1, code)
		}
	}

	// Wrong passwords for one link from many IPs trip that link's bucket.
	for i := 0; i < loginRateLimitMaxAttempts+1; i++ {
		attempt("203.0.113."+strconv.Itoa(100+i), "targetHash", "guess")
	}
	if code := attempt("203.0.113.200", "targetHash", "guess"); code != http.StatusTooManyRequests {
		t.Fatalf("VULNERABLE: distributed share-password guessing not limited, got %d", code)
	}
	// ...without touching an unrelated link from an unrelated IP.
	if code := attempt("203.0.113.201", "otherHash", "guess"); code != http.StatusUnauthorized {
		t.Fatalf("an unrelated link must not be locked, got %d", code)
	}
}

func TestGuessRateLimitedPairing(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{})
	notFound := func(_ http.ResponseWriter, _ *http.Request, _ *data) (int, error) {
		return http.StatusNotFound, nil
	}
	route := handle(guessRateLimited("pair", nil, pairGuessFailed, notFound), "", st, server)

	code := 0
	for i := 0; i < loginRateLimitMaxAttempts+2; i++ {
		req, _ := http.NewRequest(http.MethodPost, "/", nil)
		req.RemoteAddr = "203.0.113.80:1234"
		rec := httptest.NewRecorder()
		route.ServeHTTP(rec, req)
		code = rec.Code
	}
	if code != http.StatusTooManyRequests {
		t.Fatalf("VULNERABLE: pairing-code guessing not limited, got %d", code)
	}
}

// Anybody can fill the username bucket — it only takes knowing the name.
// It must therefore never hold as long as the per-IP one, or an attacker
// who never guesses right keeps the real owner out for good.
func TestUsernameLockoutIsCappedShort(t *testing.T) {
	loginAttempts = &loginAttemptTracker{byKey: make(map[string]*loginAttemptState)}

	for i := 0; i < 40; i++ {
		loginAttempts.recordFailure("user:admin")
		loginAttempts.recordFailure("ip:203.0.113.9")
	}

	_, userWait := loginAttempts.allow("user:admin")
	if userWait > usernameMaxBackoff {
		t.Errorf("username lockout = %v, must not exceed %v", userWait, usernameMaxBackoff)
	}
	_, ipWait := loginAttempts.allow("ip:203.0.113.9")
	if ipWait <= usernameMaxBackoff {
		t.Errorf("per-IP lockout = %v, want the full %v ceiling", ipWait, loginRateLimitMaxBackoff)
	}
}
