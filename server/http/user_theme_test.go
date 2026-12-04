package fbhttp

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/mux"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// putThemeRequest is what the Profile screen sends when someone picks a
// theme: the whole user, with "theme" as the only field to write.
func putThemeRequest(t *testing.T, target *users.User, theme, token string) *http.Request {
	t.Helper()
	body, err := json.Marshal(map[string]any{
		"what":  "user",
		"which": []string{"theme"},
		"data":  map[string]any{"id": target.ID, "username": target.Username, "theme": theme},
	})
	if err != nil {
		t.Fatalf("marshalling body: %v", err)
	}
	idStr := strconv.FormatUint(uint64(target.ID), 10)
	req, err := http.NewRequest(http.MethodPut, "/"+idStr, bytes.NewReader(body))
	if err != nil {
		t.Fatalf("building request: %v", err)
	}
	req.Header.Set("X-Auth", token)
	return mux.SetURLVars(req, map[string]string{"id": idStr})
}

// The web had no theme of its own — the only value was the instance-wide
// settings.Branding.Theme, which only an admin can touch. users.User.Theme is
// what lets each person choose, and it has to be writable by that person
// without being an admin: the field list in users.go is a denylist
// (NonModifiableFieldsForNonAdmin), so this is the test that would catch
// Theme ever being added to it.
func TestUserCanSetTheirOwnTheme(t *testing.T) {
	key := []byte("test-signing-key")
	st, _, regular := adminAndRegularUserStorage(t, key)

	for _, theme := range []string{"dark", "light", ""} {
		rec := httptest.NewRecorder()
		handle(userPutHandler, "", st, &settings.Server{Root: t.TempDir()}).
			ServeHTTP(rec, putThemeRequest(t, regular, theme, tokenForID(t, regular.ID, regular.Perm, key)))

		if rec.Code != http.StatusOK {
			t.Fatalf("setting theme %q: status %d, want 200 — a regular user must be able to choose their own theme", theme, rec.Code)
		}

		saved, err := st.Users.Get("", false, regular.ID)
		if err != nil {
			t.Fatalf("reading user back: %v", err)
		}
		if saved.Theme != theme {
			t.Errorf("Theme = %q, want %q", saved.Theme, theme)
		}
	}
}

// "" is Automático — a real choice, not "unset". Writing it has to clear a
// previous one, or there would be no way back to following the browser.
func TestUserCanReturnToAutomaticTheme(t *testing.T) {
	key := []byte("test-signing-key")
	st, _, regular := adminAndRegularUserStorage(t, key)

	regular.Theme = "dark"
	if err := st.Users.Update(regular, "Theme"); err != nil {
		t.Fatalf("seeding theme: %v", err)
	}

	rec := httptest.NewRecorder()
	handle(userPutHandler, "", st, &settings.Server{Root: t.TempDir()}).
		ServeHTTP(rec, putThemeRequest(t, regular, "", tokenForID(t, regular.ID, regular.Perm, key)))
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d, want 200", rec.Code)
	}

	saved, err := st.Users.Get("", false, regular.ID)
	if err != nil {
		t.Fatalf("reading user back: %v", err)
	}
	if saved.Theme != "" {
		t.Errorf("VULNERABLE: Theme = %q after choosing Automático — the automatic option is a one-way door", saved.Theme)
	}
}

// Someone else's appearance is still none of your business.
func TestUserCannotSetAnotherUsersTheme(t *testing.T) {
	key := []byte("test-signing-key")
	st, admin, regular := adminAndRegularUserStorage(t, key)

	rec := httptest.NewRecorder()
	handle(userPutHandler, "", st, &settings.Server{Root: t.TempDir()}).
		ServeHTTP(rec, putThemeRequest(t, admin, "dark", tokenForID(t, regular.ID, regular.Perm, key)))

	if rec.Code != http.StatusForbidden {
		t.Fatalf("status %d, want 403", rec.Code)
	}
	saved, err := st.Users.Get("", false, admin.ID)
	if err != nil {
		t.Fatalf("reading admin back: %v", err)
	}
	if saved.Theme != "" {
		t.Errorf("admin's theme was changed to %q by another user", saved.Theme)
	}
}

// Storing the theme is only half of it: the signed-in user the frontend
// works with is the curated userInfo inside the token, not users.User. A
// field left out of there is written by the API and never read back — the
// theme would apply once and be gone on the next load, with the API
// answering 200 the whole time. Caught exactly that way in the browser.
func TestTokenCarriesTheUsersTheme(t *testing.T) {
	key := []byte("test-signing-key")
	st, _, regular := adminAndRegularUserStorage(t, key)

	regular.Theme = "dark"
	if err := st.Users.Update(regular, "Theme"); err != nil {
		t.Fatalf("saving theme: %v", err)
	}

	stored, err := st.Users.Get("", false, regular.ID)
	if err != nil {
		t.Fatalf("reading user back: %v", err)
	}

	rec := httptest.NewRecorder()
	req, err := http.NewRequest(http.MethodPost, "/renew", nil)
	if err != nil {
		t.Fatalf("building request: %v", err)
	}
	d := &data{
		store:    st,
		settings: &settings.Settings{Key: key},
		server:   &settings.Server{Root: t.TempDir()},
		user:     stored,
	}
	if _, err := printToken(rec, req, d, stored, time.Hour, false); err != nil {
		t.Fatalf("printToken: %v", err)
	}

	// The body is the signed token; the middle segment is the claims.
	parts := strings.Split(strings.TrimSpace(rec.Body.String()), ".")
	if len(parts) != 3 {
		t.Fatalf("expected a JWT with 3 parts, got %d", len(parts))
	}
	raw, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		t.Fatalf("decoding claims: %v", err)
	}
	var claims authToken
	if err := json.Unmarshal(raw, &claims); err != nil {
		t.Fatalf("unmarshalling claims: %v", err)
	}

	if claims.User.Theme != "dark" {
		t.Errorf("VULNERABLE: the token carries theme %q, want \"dark\" — the choice is stored but never reaches the page that has to paint it", claims.User.Theme)
	}
}
