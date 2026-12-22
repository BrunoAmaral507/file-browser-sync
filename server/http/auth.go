package fbhttp

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/golang-jwt/jwt/v5/request"

	fbAuth "github.com/brunoamaral507/file-browser-sync/server/auth"
	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

const (
	DefaultTokenExpirationTime = time.Hour * 2

	// RememberTokenExpirationTime is used instead of the server's normal
	// (short) token lifetime when the login request opts into "permanecer
	// conectado" — long enough that closing the app/browser and coming back
	// days later doesn't require logging in again, unlike the normal
	// session, which is only kept alive by the auto-renew-on-activity
	// mechanism (see withUser's X-Renew-Token) and so never survives being
	// closed for longer than the short expiry.
	RememberTokenExpirationTime = time.Hour * 24 * 30

	maxAuthBodySize = 1 << 20 // 1 MiB
)

type userInfo struct {
	ID                    uint              `json:"id"`
	Locale                string            `json:"locale"`
	ViewMode              users.ViewMode    `json:"viewMode"`
	SingleClick           bool              `json:"singleClick"`
	RedirectAfterCopyMove bool              `json:"redirectAfterCopyMove"`
	Perm                  users.Permissions `json:"perm"`
	Commands              []string          `json:"commands"`
	LockPassword          bool              `json:"lockPassword"`
	HideDotfiles          bool              `json:"hideDotfiles"`
	DateFormat            bool              `json:"dateFormat"`
	Username              string            `json:"username"`
	AceEditorTheme        string            `json:"aceEditorTheme"`
	// Theme is the light/dark choice; "" is Automático. It has to travel in
	// here, not just be stored: this struct — not users.User — is what the
	// frontend receives as the signed-in user, so a field left out of it is
	// written by the API and never read back.
	Theme string `json:"theme"`
}

type authToken struct {
	User userInfo `json:"user"`
	// Remember carries the login request's "permanecer conectado" choice
	// forward into renewals (see renewHandler) — without it, a token
	// started long-lived would quietly fall back to the short default
	// duration the moment it auto-renews, defeating the point.
	Remember bool `json:"remember,omitempty"`
	jwt.RegisteredClaims
}

type extractor []string

func (e extractor) ExtractToken(r *http.Request) (string, error) {
	token, _ := request.HeaderExtractor{"X-Auth"}.ExtractToken(r)

	// Checks if the token isn't empty and if it contains two dots.
	// The former prevents incompatibility with URLs that previously
	// used basic auth.
	if token != "" && strings.Count(token, ".") == 2 {
		return token, nil
	}

	if r.Method == http.MethodGet || cookieAuthAllowed(r) {
		cookie, _ := r.Cookie(authCookieName)
		if cookie != nil && strings.Count(cookie.Value, ".") == 2 {
			return cookie.Value, nil
		}
	}

	return "", request.ErrNoTokenInRequest
}

// authCookieName is the session cookie the server sets on login/renew
// (HttpOnly — the web UI can no longer read or write it, see
// setAuthCookie). Other requests still have to present the token in X-Auth:
// the cookie alone only authenticates GETs (downloads, previews, <img>) and
// /api/renew, the one write that turns it back into an in-memory token when
// the page loads. Requiring X-Auth on every other write is what keeps the
// cookie from being usable for CSRF.
const authCookieName = "auth"

type cookieAuthKey struct{}

// allowCookieAuth lets the wrapped route authenticate with the auth cookie
// even though it is not a GET.
func allowCookieAuth(fn handleFunc) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		r = r.WithContext(context.WithValue(r.Context(), cookieAuthKey{}, true))
		return fn(w, r, d)
	}
}

func cookieAuthAllowed(r *http.Request) bool {
	allowed, _ := r.Context().Value(cookieAuthKey{}).(bool)
	return allowed
}

// setAuthCookie stores the token as an HttpOnly cookie: script on the page
// (an XSS) can no longer read it out of document.cookie or localStorage.
// A "permanecer conectado" session lives as long as its token; a normal one
// is a browser-session cookie. Secure whenever the request arrived over
// HTTPS, directly or through a proxy that says so.
func setAuthCookie(w http.ResponseWriter, r *http.Request, d *data, token string, maxAge int) {
	http.SetCookie(w, &http.Cookie{
		Name:     authCookieName,
		Value:    token,
		Path:     cookiePath(d),
		MaxAge:   maxAge,
		HttpOnly: true,
		SameSite: http.SameSiteStrictMode,
		Secure:   r.TLS != nil || strings.EqualFold(r.Header.Get("X-Forwarded-Proto"), "https"),
	})
}

func cookiePath(d *data) string {
	if d.server == nil || d.server.BaseURL == "" {
		return "/"
	}
	return d.server.BaseURL + "/"
}

// logoutHandler clears the auth cookie — the page cannot, since it is
// HttpOnly. It needs no authentication: clearing a cookie the caller holds
// grants nothing.
var logoutHandler = func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	setAuthCookie(w, r, d, "", -1)
	w.WriteHeader(http.StatusNoContent)
	return 0, nil
}

func renewableErr(err error, r *http.Request, d *data, tk *authToken) bool {
	if d.settings.AuthMethod != fbAuth.MethodProxyAuth || err == nil {
		return false
	}

	if d.settings.LogoutPage == settings.DefaultLogoutPage {
		return false
	}

	if !errors.Is(err, jwt.ErrTokenExpired) {
		return false
	}

	// The expiration is only waived because the trusted proxy, not the token,
	// decides when the session ends. Require the proxy to still assert the same
	// identity on this request, otherwise a token that leaked before it expired
	// would authenticate on its own forever.
	return proxyAsserts(r, d, tk.User.ID)
}

// proxyAsserts reports whether the proxy-auth header on r identifies the user
// the token was issued for. The username is resolved through the user store, so
// that it is matched exactly as a regular proxy login would match it.
func proxyAsserts(r *http.Request, d *data, id uint) bool {
	auther, err := d.store.Auth.Get(fbAuth.MethodProxyAuth)
	if err != nil {
		return false
	}

	proxy, ok := auther.(*fbAuth.ProxyAuth)
	if !ok || proxy.Header == "" {
		return false
	}

	username := r.Header.Get(proxy.Header)
	if username == "" {
		return false
	}

	user, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, username)
	if err != nil {
		return false
	}

	return user.ID == id
}

func withUser(fn handleFunc) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		keyFunc := func(_ *jwt.Token) (interface{}, error) {
			return d.settings.Key, nil
		}

		var tk authToken
		p := jwt.NewParser(jwt.WithValidMethods([]string{jwt.SigningMethodHS256.Alg()}), jwt.WithExpirationRequired())
		token, err := request.ParseFromRequest(r, &extractor{}, keyFunc, request.WithClaims(&tk), request.WithParser(p))
		if (err != nil || !token.Valid) && !renewableErr(err, r, d, &tk) {
			return http.StatusUnauthorized, nil
		}

		expiresSoon := tk.ExpiresAt != nil && time.Until(tk.ExpiresAt.Time) < time.Hour
		updated := tk.IssuedAt != nil && tk.IssuedAt.Unix() < d.store.Users.LastUpdate(tk.User.ID)

		if expiresSoon || updated {
			w.Header().Add("X-Renew-Token", "true")
		}

		d.remember = tk.Remember

		d.user, err = d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, tk.User.ID)
		if err != nil {
			return http.StatusInternalServerError, err
		}

		// Changing the password signs every other device out.
		if d.user.PasswordChangedAt > 0 && (tk.IssuedAt == nil || tk.IssuedAt.Unix() < d.user.PasswordChangedAt) {
			return http.StatusUnauthorized, nil
		}

		canonicalizeRequestPath(r)
		if id, ok := grantFromContext(r); ok {
			if status, err := applyGrant(d, id); status != 0 {
				return status, err
			}
		} else {
			// Someone else's item shown in the person's own files.
			r2, status, err := applyMount(d, r)
			if status != 0 {
				drainRequestBody(r)
				return status, err
			}
			r = r2
		}
		d.touched = []touchedPath{d.at(r.URL.Path)}
		if d.refuseFormer != nil {
			if err := d.refuseFormer(d.touched[0].owner, d.touched[0].path); err != nil {
				drainRequestBody(r)
				return errToStatus(err), err
			}
		}
		return fn(w, r, d)
	}
}

func withAdmin(fn handleFunc) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if !d.user.Perm.Admin {
			return http.StatusForbidden, nil
		}

		return fn(w, r, d)
	})
}

func loginHandler(tokenExpireTime time.Duration) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if r.Body != nil {
			r.Body = http.MaxBytesReader(w, r.Body, maxAuthBodySize)
		}

		// "remember" is read generically here (not added to the jsonCred
		// struct each Auther.Auth implementation decodes its own body into)
		// so it works the same regardless of auth method — the body is
		// re-wrapped afterward so Auth() still sees the full, unconsumed
		// request it expects. A body-less request (e.g. proxy auth) simply
		// has no "remember" to find, which is fine: it defaults to false.
		remember := false
		if r.Body != nil {
			bodyBytes, err := io.ReadAll(r.Body)
			if err != nil {
				return http.StatusBadRequest, err
			}
			var body struct {
				Remember bool `json:"remember"`
			}
			_ = json.Unmarshal(bodyBytes, &body)
			remember = body.Remember
			r.Body = io.NopCloser(bytes.NewReader(bodyBytes))
		}

		auther, err := d.store.Auth.Get(d.settings.AuthMethod)
		if err != nil {
			return http.StatusInternalServerError, err
		}

		user, err := auther.Auth(r, d.store.Users, d.settings, d.server)
		switch {
		case errors.Is(err, os.ErrPermission):
			return http.StatusForbidden, nil
		case err != nil:
			return http.StatusInternalServerError, err
		}

		expireTime := tokenExpireTime
		if remember {
			expireTime = RememberTokenExpirationTime
		}

		// A successful login is the one request worth a line of its own: a
		// failed one already leaves a trace (every status >= 400 is logged in
		// data.go), so without this the log shows the attempts and never the
		// one that worked — exactly backwards for reading an incident later,
		// or for fail2ban. Username and IP, nothing else: no token, and no
		// path that would say what the person went on to open.
		log.Printf("login: %s from %s", user.Username, clientIP(r, d.server))

		return printToken(w, r, d, user, expireTime, remember)
	}
}

type signupBody struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

var signupHandler = func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	if !d.settings.Signup {
		return http.StatusMethodNotAllowed, nil
	}

	if r.Body == nil {
		return http.StatusBadRequest, nil
	}

	r.Body = http.MaxBytesReader(w, r.Body, maxAuthBodySize)

	info := &signupBody{}
	err := json.NewDecoder(r.Body).Decode(info)
	if err != nil {
		return http.StatusBadRequest, err
	}

	if info.Password == "" || info.Username == "" {
		return http.StatusBadRequest, nil
	}

	user := &users.User{
		Username: info.Username,
	}

	d.settings.Defaults.Apply(user)

	// Users signed up via the signup handler should never become admins, even
	// if that is the default permission.
	user.Perm.Admin = false

	// Self-registered users should not inherit execution capabilities from
	// default settings, regardless of what the administrator has configured
	// as the default. Execution rights must be explicitly granted by an admin.
	user.Perm.Execute = false
	user.Commands = []string{}

	pwd, err := users.ValidateAndHashPwd(info.Password, d.settings.MinimumPasswordLength)
	if err != nil {
		return http.StatusBadRequest, err
	}

	user.Password = pwd

	derivedScope, err := d.settings.CreateUserHome(user, d.server.Root, false)
	if err != nil {
		return http.StatusInternalServerError, err
	}

	log.Printf("new user: %s, home dir: [%s].", user.Username, user.Scope)

	err = d.store.Users.SaveProvisioned(user, derivedScope)
	if errors.Is(err, fberrors.ErrExist) {
		return http.StatusConflict, err
	} else if err != nil {
		return http.StatusInternalServerError, err
	}

	return http.StatusOK, nil
}

func renewHandler(tokenExpireTime time.Duration) handleFunc {
	// The cookie is accepted here so a page load can resume the session
	// without the token ever being kept where script can read it.
	return allowCookieAuth(withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		w.Header().Set("X-Renew-Token", "false")
		// Carries the ORIGINAL login's "permanecer conectado" choice
		// forward (see withUser) — a token started long-lived must keep
		// renewing long-lived, or it would quietly fall back to the short
		// default the moment it auto-renews, defeating the point.
		expireTime := tokenExpireTime
		if d.remember {
			expireTime = RememberTokenExpirationTime
		}
		return printToken(w, r, d, d.user, expireTime, d.remember)
	}))
}

func printToken(w http.ResponseWriter, r *http.Request, d *data, user *users.User, tokenExpirationTime time.Duration, remember bool) (int, error) {
	claims := &authToken{
		User: userInfo{
			ID:                    user.ID,
			Locale:                user.Locale,
			ViewMode:              user.ViewMode,
			SingleClick:           user.SingleClick,
			RedirectAfterCopyMove: user.RedirectAfterCopyMove,
			Perm:                  user.Perm,
			LockPassword:          user.LockPassword,
			Commands:              user.Commands,
			HideDotfiles:          user.HideDotfiles,
			DateFormat:            user.DateFormat,
			Username:              user.Username,
			AceEditorTheme:        user.AceEditorTheme,
			Theme:                 user.Theme,
		},
		Remember: remember,
		RegisteredClaims: jwt.RegisteredClaims{
			IssuedAt:  jwt.NewNumericDate(time.Now()),
			ExpiresAt: jwt.NewNumericDate(time.Now().Add(tokenExpirationTime)),
			Issuer:    "File Browser",
		},
	}

	token := jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
	signed, err := token.SignedString(d.settings.Key)
	if err != nil {
		return http.StatusInternalServerError, err
	}

	maxAge := 0
	if remember {
		maxAge = int(tokenExpirationTime.Seconds())
	}
	setAuthCookie(w, r, d, signed, maxAge)

	w.Header().Set("Content-Type", "text/plain")
	if _, err := w.Write([]byte(signed)); err != nil {
		return http.StatusInternalServerError, err
	}
	return 0, nil
}
