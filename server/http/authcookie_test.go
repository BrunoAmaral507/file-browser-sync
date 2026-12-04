package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func loginCookie(t *testing.T, route http.Handler, body string) *http.Cookie {
	t.Helper()
	req, _ := http.NewRequest(http.MethodPost, "/login", strings.NewReader(body))
	req.RemoteAddr = "198.51.100.2:54321"
	rec := httptest.NewRecorder()
	route.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("login: expected 200, got %d body=%q", rec.Code, rec.Body.String())
	}
	for _, c := range rec.Result().Cookies() {
		if c.Name == authCookieName {
			if c.Value != rec.Body.String() {
				t.Fatal("expected the cookie to carry the same token as the body")
			}
			return c
		}
	}
	t.Fatal("expected login to set the auth cookie")
	return nil
}

// VULNERABLE regression this guards against: the web UI used to write the
// token into document.cookie (never HttpOnly) and localStorage itself, so
// any script running on the page could read the session out.
func TestLoginSetsAnHttpOnlyStrictCookie(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	route := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)

	c := loginCookie(t, route, `{"username":"alice","password":"correct-horse-battery"}`)
	if !c.HttpOnly {
		t.Error("VULNERABLE: auth cookie is readable by script (not HttpOnly)")
	}
	if c.SameSite != http.SameSiteStrictMode {
		t.Errorf("expected SameSite=Strict, got %v", c.SameSite)
	}
	if c.Path != "/" {
		t.Errorf("expected Path=/, got %q", c.Path)
	}
	if c.MaxAge != 0 {
		t.Errorf("a normal login must be a browser-session cookie, got MaxAge=%d", c.MaxAge)
	}
	if c.Secure {
		t.Error("plain HTTP request: the cookie must not be Secure or the browser drops it")
	}

	remembered := loginCookie(t, route, `{"username":"alice","password":"correct-horse-battery","remember":true}`)
	if remembered.MaxAge < int(RememberTokenExpirationTime.Seconds())-60 {
		t.Errorf("a remembered login must outlive the browser session, got MaxAge=%d", remembered.MaxAge)
	}
}

func TestAuthCookieIsSecureBehindHTTPS(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	route := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)

	req, _ := http.NewRequest(http.MethodPost, "/login", strings.NewReader(`{"username":"alice","password":"correct-horse-battery"}`))
	req.RemoteAddr = "198.51.100.3:54321"
	req.Header.Set("X-Forwarded-Proto", "https")
	rec := httptest.NewRecorder()
	route.ServeHTTP(rec, req)
	for _, c := range rec.Result().Cookies() {
		if c.Name == authCookieName && !c.Secure {
			t.Fatal("expected a Secure cookie for an HTTPS request")
		}
	}
}

func TestRenewAcceptsTheCookieAlone(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	loginRoute := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)
	renewRoute := handle(renewHandler(DefaultTokenExpirationTime), "", st, server)

	c := loginCookie(t, loginRoute, `{"username":"alice","password":"correct-horse-battery","remember":true}`)

	req, _ := http.NewRequest(http.MethodPost, "/renew", nil)
	req.AddCookie(&http.Cookie{Name: authCookieName, Value: c.Value})
	rec := httptest.NewRecorder()
	renewRoute.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("renew with only the cookie: expected 200, got %d", rec.Code)
	}
	if tk := decodeAuthToken(t, rec.Body.String(), []byte("test-signing-key")); !tk.Remember {
		t.Error("expected the renewed token to stay remembered")
	}
}

// The cookie must not authenticate any other write: those still need the
// token in X-Auth, which a cross-site form cannot send.
func TestCookieAloneDoesNotAuthenticateOtherWrites(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{"alice": "correct-horse-battery"})
	loginRoute := handle(loginHandler(DefaultTokenExpirationTime), "", st, server)
	reached := false
	writeRoute := handle(withUser(func(_ http.ResponseWriter, _ *http.Request, _ *data) (int, error) {
		reached = true
		return 0, nil
	}), "", st, server)

	c := loginCookie(t, loginRoute, `{"username":"alice","password":"correct-horse-battery"}`)

	req, _ := http.NewRequest(http.MethodPost, "/anything", nil)
	req.AddCookie(&http.Cookie{Name: authCookieName, Value: c.Value})
	rec := httptest.NewRecorder()
	writeRoute.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized || reached {
		t.Fatalf("VULNERABLE: a POST authenticated with only the cookie (status %d)", rec.Code)
	}
}

func TestLogoutClearsTheCookie(t *testing.T) {
	st, server := jsonAuthStorage(t, map[string]string{})
	route := handle(logoutHandler, "", st, server)

	req, _ := http.NewRequest(http.MethodPost, "/logout", nil)
	rec := httptest.NewRecorder()
	route.ServeHTTP(rec, req)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("expected 204, got %d", rec.Code)
	}
	cleared := false
	for _, c := range rec.Result().Cookies() {
		if c.Name == authCookieName && c.MaxAge < 0 && c.Value == "" {
			cleared = true
		}
	}
	if !cleared {
		t.Fatal("expected logout to expire the auth cookie")
	}
}
