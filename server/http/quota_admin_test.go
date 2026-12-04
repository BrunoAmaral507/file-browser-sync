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
	"github.com/golang-jwt/jwt/v5"
	"github.com/gorilla/mux"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func adminAndRegularUserStorage(t *testing.T, key []byte) (*storage.Storage, *users.User, *users.User) {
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

	admin := &users.User{Username: "admin", Password: "pw", Perm: users.Permissions{Admin: true}}
	if err := st.Users.Save(admin); err != nil {
		t.Fatalf("failed to save admin: %v", err)
	}
	regular := &users.User{Username: "regular", Password: "pw"}
	if err := st.Users.Save(regular); err != nil {
		t.Fatalf("failed to save regular user: %v", err)
	}
	if err := st.Settings.Save(&settings.Settings{Key: key}); err != nil {
		t.Fatalf("failed to save settings: %v", err)
	}
	return st, admin, regular
}

// tokenForID signs a valid token for an arbitrary user ID, unlike signToken
// (resource_test.go) which always encodes ID 1.
func tokenForID(t *testing.T, id uint, perm users.Permissions, key []byte) string {
	t.Helper()
	claims := &authToken{
		User: userInfo{ID: id, Username: "x", Perm: perm},
		RegisteredClaims: jwt.RegisteredClaims{
			IssuedAt:  jwt.NewNumericDate(time.Now().Add(-time.Minute)),
			ExpiresAt: jwt.NewNumericDate(time.Now().Add(time.Hour)),
		},
	}
	signed, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString(key)
	if err != nil {
		t.Fatalf("failed to sign token: %v", err)
	}
	return signed
}

func putUserRequest(t *testing.T, id uint, token, body string) *http.Request {
	t.Helper()
	idStr := strconv.FormatUint(uint64(id), 10)
	req, err := http.NewRequest(http.MethodPut, "/"+idStr, strings.NewReader(body))
	if err != nil {
		t.Fatalf("failed to build request: %v", err)
	}
	req.Header.Set("X-Auth", token)
	return mux.SetURLVars(req, map[string]string{"id": idStr})
}

func TestUserPutRejectsQuotaChangeFromNonAdmin(t *testing.T) {
	key := []byte("test-signing-key")
	st, _, regular := adminAndRegularUserStorage(t, key)
	token := tokenForID(t, regular.ID, regular.Perm, key)

	body := `{"what":"user","which":["quotaBytes"],"data":{"id":` +
		strconv.FormatUint(uint64(regular.ID), 10) + `,"quotaBytes":999999999}}`
	req := putUserRequest(t, regular.ID, token, body)
	rec := httptest.NewRecorder()
	handle(userPutHandler, "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code != http.StatusForbidden {
		t.Fatalf("VULNERABLE: expected 403 when a non-admin sets their own quota, got %d body=%q", rec.Code, rec.Body.String())
	}

	got, err := st.Users.Get("", false, regular.ID)
	if err != nil {
		t.Fatalf("failed to reload user: %v", err)
	}
	if got.QuotaBytes != 0 {
		t.Errorf("VULNERABLE: quota was changed to %d despite the rejection", got.QuotaBytes)
	}
}

func TestUserPutAllowsQuotaChangeFromAdmin(t *testing.T) {
	key := []byte("test-signing-key")
	st, admin, regular := adminAndRegularUserStorage(t, key)
	token := tokenForID(t, admin.ID, admin.Perm, key)

	const newQuota = 5_000_000_000
	body := `{"what":"user","which":["quotaBytes"],"data":{"id":` +
		strconv.FormatUint(uint64(regular.ID), 10) + `,"quotaBytes":` + strconv.Itoa(newQuota) + `}}`
	req := putUserRequest(t, regular.ID, token, body)
	rec := httptest.NewRecorder()
	handle(userPutHandler, "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 when an admin sets another user's quota, got %d body=%q", rec.Code, rec.Body.String())
	}

	got, err := st.Users.Get("", false, regular.ID)
	if err != nil {
		t.Fatalf("failed to reload user: %v", err)
	}
	if got.QuotaBytes != newQuota {
		t.Errorf("QuotaBytes = %d, want %d", got.QuotaBytes, newQuota)
	}
}
