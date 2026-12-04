package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

func decodeAuthToken(t *testing.T, raw string, signingKey []byte) *authToken {
	t.Helper()
	var tk authToken
	_, err := jwt.ParseWithClaims(raw, &tk, func(*jwt.Token) (interface{}, error) {
		return signingKey, nil
	})
	if err != nil {
		t.Fatalf("parsing issued token: %v", err)
	}
	return &tk
}

func doLogin(t *testing.T, route http.Handler, body string) string {
	t.Helper()
	req, _ := http.NewRequest(http.MethodPost, "/login", strings.NewReader(body))
	req.RemoteAddr = "198.51.100.1:54321"
	rec := httptest.NewRecorder()
	route.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("login: expected 200, got %d body=%q", rec.Code, rec.Body.String())
	}
	return rec.Body.String()
}

// VULNERABLE regression this guards against: before "remember" was read in
// loginHandler, every login (regardless of what the client asked for) got
// the server's short default token lifetime — "permanecer conectado" had no
// effect, so closing the app/browser and coming back after the normal
// expiry window always required logging in again.
func TestLoginRememberIssuesALongLivedToken(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	route := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)

	raw := doLogin(t, route, `{"username":"alice","password":"correct-horse-battery","remember":true}`)
	tk := decodeAuthToken(t, raw, []byte("test-signing-key"))

	if !tk.Remember {
		t.Error("expected the issued token to carry Remember=true")
	}
	gotTTL := time.Until(tk.ExpiresAt.Time)
	if gotTTL < RememberTokenExpirationTime-time.Minute {
		t.Errorf("expected a ~%s token lifetime, got %s", RememberTokenExpirationTime, gotTTL)
	}
}

func TestLoginWithoutRememberIssuesTheNormalShortToken(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	route := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)

	raw := doLogin(t, route, `{"username":"alice","password":"correct-horse-battery"}`)
	tk := decodeAuthToken(t, raw, []byte("test-signing-key"))

	if tk.Remember {
		t.Error("expected Remember=false when the login request didn't ask for it")
	}
	gotTTL := time.Until(tk.ExpiresAt.Time)
	if gotTTL > DefaultTokenExpirationTime+time.Minute {
		t.Errorf("expected the normal short-lived (~%s) token, got %s", DefaultTokenExpirationTime, gotTTL)
	}
}

// VULNERABLE regression this guards against: renewHandler used to always
// reissue the server's short default duration, regardless of what the
// original login asked for — a "remembered" session would silently drop
// back to the short lifetime the very first time it auto-renewed (the
// common case: the app stays open past the first hour), defeating
// "permanecer conectado" in practice even though the initial login token
// itself looked correct.
func TestRenewOfARememberedTokenStaysLongLived(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	loginRoute := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)
	renewRoute := handle(renewHandler(DefaultTokenExpirationTime), "", st, server)

	originalRaw := doLogin(t, loginRoute, `{"username":"alice","password":"correct-horse-battery","remember":true}`)

	req, _ := http.NewRequest(http.MethodPost, "/renew", nil)
	req.Header.Set("X-Auth", originalRaw)
	rec := httptest.NewRecorder()
	renewRoute.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("renew: expected 200, got %d body=%q", rec.Code, rec.Body.String())
	}

	renewed := decodeAuthToken(t, rec.Body.String(), []byte("test-signing-key"))
	if !renewed.Remember {
		t.Error("expected the renewed token to still carry Remember=true")
	}
	gotTTL := time.Until(renewed.ExpiresAt.Time)
	if gotTTL < RememberTokenExpirationTime-time.Minute {
		t.Errorf("expected the renewed token to keep the ~%s lifetime, got %s", RememberTokenExpirationTime, gotTTL)
	}
}

func TestRenewOfANormalTokenStaysShortLived(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	loginRoute := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)
	renewRoute := handle(renewHandler(DefaultTokenExpirationTime), "", st, server)

	originalRaw := doLogin(t, loginRoute, `{"username":"alice","password":"correct-horse-battery"}`)

	req, _ := http.NewRequest(http.MethodPost, "/renew", nil)
	req.Header.Set("X-Auth", originalRaw)
	rec := httptest.NewRecorder()
	renewRoute.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("renew: expected 200, got %d body=%q", rec.Code, rec.Body.String())
	}

	renewed := decodeAuthToken(t, rec.Body.String(), []byte("test-signing-key"))
	if renewed.Remember {
		t.Error("expected a normal (non-remembered) token to stay Remember=false after renewal")
	}
	gotTTL := time.Until(renewed.ExpiresAt.Time)
	if gotTTL > DefaultTokenExpirationTime+time.Minute {
		t.Errorf("expected the renewed token to keep the normal short (~%s) lifetime, got %s", DefaultTokenExpirationTime, gotTTL)
	}
}
