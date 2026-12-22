package fbhttp

import (
	"bytes"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
)

// Two-layer login rate limiting: one bucket per client IP and one per
// username, so a distributed brute force (many IPs, one account) is caught by
// the username bucket even though each IP alone stays under the per-IP limit.
const (
	loginRateLimitWindow      = 15 * time.Minute
	loginRateLimitMaxAttempts = 5
	loginRateLimitBaseBackoff = 2 * time.Second
	loginRateLimitMaxBackoff  = 5 * time.Minute

	// usernameMaxBackoff caps the username bucket well below the per-IP
	// one. Anybody can fill a username bucket — it only takes knowing the
	// name — so a 5-minute ceiling let an attacker who never guesses
	// anything keep the real owner locked out of their own server
	// indefinitely, from every address. A minute still cuts a distributed
	// brute force down to about five guesses a minute for that account,
	// which is hopeless for guessing a password, while the owner is never
	// kept out for longer than that.
	usernameMaxBackoff = time.Minute
)

type loginAttemptState struct {
	windowStart time.Time
	failures    int
	lockedUntil time.Time
}

type loginAttemptTracker struct {
	mu        sync.Mutex
	byKey     map[string]*loginAttemptState
	lastPrune time.Time
}

var loginAttempts = &loginAttemptTracker{byKey: make(map[string]*loginAttemptState)}

// prune drops every key whose window has expired and that is not locked
// out, at most once per window. Without it, byKey grows by one entry per
// distinct IP/username that ever failed — unbounded under a scan from many
// addresses. Called with t.mu held.
func (t *loginAttemptTracker) prune(now time.Time) {
	if now.Sub(t.lastPrune) < loginRateLimitWindow {
		return
	}
	t.lastPrune = now
	for key, st := range t.byKey {
		if now.Sub(st.windowStart) > loginRateLimitWindow && now.After(st.lockedUntil) {
			delete(t.byKey, key)
		}
	}
}

// allow reports whether an attempt for key is currently permitted, and if
// not, how long the caller must wait before retrying.
func (t *loginAttemptTracker) allow(key string) (bool, time.Duration) {
	t.mu.Lock()
	defer t.mu.Unlock()

	st, ok := t.byKey[key]
	if !ok || time.Now().After(st.lockedUntil) {
		return true, 0
	}

	return false, time.Until(st.lockedUntil)
}

func (t *loginAttemptTracker) recordFailure(key string) {
	t.mu.Lock()
	defer t.mu.Unlock()
	t.count(key)
}

// take counts one attempt on every key, unless one of them is locked: then
// nothing is counted, locks is nil and the wait is returned. locks is what
// giveBack needs to undo it.
func (t *loginAttemptTracker) take(keys []string) (locks []time.Time, retryAfter time.Duration) {
	t.mu.Lock()
	defer t.mu.Unlock()
	for _, key := range keys {
		if st, ok := t.byKey[key]; ok {
			if wait := time.Until(st.lockedUntil); wait > 0 {
				return nil, wait
			}
		}
	}
	for _, key := range keys {
		locks = append(locks, t.count(key))
	}
	return locks, 0
}

// giveBack undoes one counted attempt, and the lock it set if it still is
// the one in force.
func (t *loginAttemptTracker) giveBack(key string, lock time.Time) {
	t.mu.Lock()
	defer t.mu.Unlock()
	st, ok := t.byKey[key]
	if !ok {
		return
	}
	st.failures = max(st.failures-1, 0)
	if st.lockedUntil.Equal(lock) {
		st.lockedUntil = time.Time{}
	}
}

// count adds one attempt to key and returns its lock. Called with t.mu held.
func (t *loginAttemptTracker) count(key string) time.Time {
	now := time.Now()
	t.prune(now)
	st, ok := t.byKey[key]
	if !ok || now.Sub(st.windowStart) > loginRateLimitWindow {
		st = &loginAttemptState{windowStart: now}
		t.byKey[key] = st
	}

	st.failures++
	if st.failures > loginRateLimitMaxAttempts {
		shift := min(st.failures-loginRateLimitMaxAttempts-1, 10)
		backoff := loginRateLimitBaseBackoff * time.Duration(int64(1)<<uint(shift))
		if backoff > maxBackoffFor(key) {
			backoff = maxBackoffFor(key)
		}
		st.lockedUntil = now.Add(backoff)
	}
	return st.lockedUntil
}

// maxBackoffFor caps how long a bucket can stay locked. A bucket anybody
// can fill on someone else's behalf — the one keyed by username — is
// capped low, see usernameMaxBackoff.
func maxBackoffFor(key string) time.Duration {
	if strings.HasPrefix(key, "user:") {
		return usernameMaxBackoff
	}
	return loginRateLimitMaxBackoff
}

func (t *loginAttemptTracker) recordSuccess(key string) {
	t.mu.Lock()
	defer t.mu.Unlock()
	delete(t.byKey, key)
}

// loginRateLimited wraps a login handleFunc with the two-layer limiter above.
// It must run before the request body is consumed by the underlying auther,
// so it peeks the username itself and restores the body afterwards.
//
// The attempt is counted before the password is checked: many sent at once
// would otherwise all get in before the first one failed. A login that works
// clears the username's bucket but only takes its own attempt off the IP's —
// or signing in to one's own account would buy fresh guesses at others.
func loginRateLimited(fn handleFunc) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		ipKey, userKey := "ip:"+clientIP(r, d.server), ""
		keys := []string{ipKey}
		if username := peekLoginUsername(r); username != "" {
			userKey = "user:" + username
			keys = append(keys, userKey)
		}

		locks, retryAfter := loginAttempts.take(keys)
		if locks == nil {
			return tooManyAttempts(w, retryAfter), nil
		}

		status, err := fn(w, r, d)

		if status != http.StatusForbidden && status != http.StatusUnauthorized {
			for i, key := range keys {
				loginAttempts.giveBack(key, locks[i])
			}
			if status == 0 && userKey != "" {
				loginAttempts.recordSuccess(userKey)
			}
		}

		return status, err
	}
}

// guessRateLimited applies the same backoff to the other endpoints that
// accept a guessable secret or create something without a login: a share
// password, a device pairing code, a signup. scope keeps their buckets apart
// from login's (failing share passwords must not lock anyone out of
// logging in); extraKey, when it returns non-empty, adds a bucket for the
// thing under attack (e.g. one share link), catching guesses spread over
// many IPs. failed decides which outcomes count. Unlike login, a success
// never clears the IP bucket: here an attacker could reset their own
// counter with a request that trivially succeeds (an unprotected share,
// their own pairing code), so the window expiring is the only reset.
func guessRateLimited(scope string, extraKey func(*http.Request) string, failed func(*http.Request, int) bool, fn handleFunc) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		keys := []string{scope + ":ip:" + clientIP(r, d.server)}
		if extraKey != nil {
			if k := extraKey(r); k != "" {
				keys = append(keys, scope+":"+k)
			}
		}

		if status := checkAttempts(w, keys); status != 0 {
			return status, nil
		}

		status, err := fn(w, r, d)
		if failed(r, status) {
			for _, key := range keys {
				loginAttempts.recordFailure(key)
			}
		}
		return status, err
	}
}

// checkAttempts returns 429 (with Retry-After set) when any key is locked
// out, 0 otherwise.
func checkAttempts(w http.ResponseWriter, keys []string) int {
	for _, key := range keys {
		if ok, retryAfter := loginAttempts.allow(key); !ok {
			return tooManyAttempts(w, retryAfter)
		}
	}
	return 0
}

func tooManyAttempts(w http.ResponseWriter, retryAfter time.Duration) int {
	w.Header().Set("Retry-After", strconv.Itoa(int(retryAfter.Seconds())+1))
	return http.StatusTooManyRequests
}

// shareGuessFailed counts only a wrong password actually submitted: the web
// UI first opens a protected share without one (401) to learn it must ask,
// and that visit is not a guess.
func shareGuessFailed(r *http.Request, status int) bool {
	return status == http.StatusUnauthorized && r.Header.Get("X-SHARE-PASSWORD") != ""
}

// shareHashKey is the link hash of a public share/dl request (the path has
// the /api/public/... prefix already stripped).
func shareHashKey(r *http.Request) string {
	id, _ := ifPathWithName(r)
	if id == "" {
		return ""
	}
	return "link:" + id
}

// pairGuessFailed: an unknown or expired pairing code is a 404.
func pairGuessFailed(_ *http.Request, status int) bool {
	return status == http.StatusNotFound
}

// signupAttempt counts every signup that went through, successful or not:
// what is limited there is account creation itself, not a guess.
func signupAttempt(_ *http.Request, status int) bool {
	return status != http.StatusTooManyRequests
}

// clientIP is the address rate limiting and logs attribute a request to.
// X-Forwarded-For / X-Real-Ip are honoured only when the direct peer is one
// of the configured trusted proxies (settings.Server.TrustedProxies):
// otherwise anyone could send a fresh fake address with every attempt and
// never hit a per-IP limit. Behind a trusted proxy, the client is the
// right-most X-Forwarded-For entry that is not itself a trusted proxy.
func clientIP(r *http.Request, server *settings.Server) string {
	peer, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		peer = r.RemoteAddr
	}
	if server == nil || server.TrustedProxies == "" {
		return peer
	}
	trusted := parseTrustedProxies(server.TrustedProxies)
	if !ipTrusted(peer, trusted) {
		return peer
	}

	if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
		hops := strings.Split(xff, ",")
		for i := len(hops) - 1; i >= 0; i-- {
			hop := strings.TrimSpace(hops[i])
			if hop == "" {
				continue
			}
			if !ipTrusted(hop, trusted) {
				return hop
			}
		}
	}
	if real := strings.TrimSpace(r.Header.Get("X-Real-Ip")); real != "" {
		return real
	}
	return peer
}

var trustedProxiesCache sync.Map // config string -> []*net.IPNet

// parseTrustedProxies reads a comma-separated list of IPs and CIDRs;
// invalid entries are skipped (never widened into "trust everything").
func parseTrustedProxies(list string) []*net.IPNet {
	if v, ok := trustedProxiesCache.Load(list); ok {
		return v.([]*net.IPNet)
	}
	var nets []*net.IPNet
	for _, entry := range strings.Split(list, ",") {
		entry = strings.TrimSpace(entry)
		if entry == "" {
			continue
		}
		if !strings.Contains(entry, "/") {
			ip := net.ParseIP(entry)
			if ip == nil {
				continue
			}
			bits := 128
			if ip.To4() != nil {
				ip = ip.To4()
				bits = 32
			}
			nets = append(nets, &net.IPNet{IP: ip, Mask: net.CIDRMask(bits, bits)})
			continue
		}
		if _, n, err := net.ParseCIDR(entry); err == nil {
			nets = append(nets, n)
		}
	}
	trustedProxiesCache.Store(list, nets)
	return nets
}

func ipTrusted(addr string, trusted []*net.IPNet) bool {
	ip := net.ParseIP(addr)
	if ip == nil {
		return false
	}
	for _, n := range trusted {
		if n.Contains(ip) {
			return true
		}
	}
	return false
}

// peekLoginUsername best-effort extracts the username from a login request
// body without consuming it, restoring r.Body so the real auther can still
// decode it normally. Any failure to read/parse just means username-based
// limiting is skipped for this request; IP-based limiting still applies.
func peekLoginUsername(r *http.Request) string {
	if r.Body == nil {
		return ""
	}

	body, err := io.ReadAll(io.LimitReader(r.Body, maxAuthBodySize))
	r.Body = io.NopCloser(bytes.NewReader(body))
	if err != nil {
		return ""
	}

	var cred struct {
		Username string `json:"username"`
	}
	// A Decoder, like the auther's: Unmarshal refuses a body with anything
	// after the JSON, which hid the username from the limit.
	_ = json.NewDecoder(bytes.NewReader(body)).Decode(&cred)
	return cred.Username
}
