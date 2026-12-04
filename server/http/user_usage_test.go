package fbhttp

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"testing"

	"github.com/gorilla/mux"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func getUserUsageRequest(t *testing.T, id uint, token string) *http.Request {
	t.Helper()
	idStr := strconv.FormatUint(uint64(id), 10)
	req, err := http.NewRequest(http.MethodGet, "/"+idStr+"/usage", nil)
	if err != nil {
		t.Fatalf("failed to build request: %v", err)
	}
	req.Header.Set("X-Auth", token)
	return mux.SetURLVars(req, map[string]string{"id": idStr})
}

func TestUserUsageReportsUsedBytesAndQuotaToAdmin(t *testing.T) {
	key := []byte("test-signing-key")
	st, admin, regular := adminAndRegularUserStorage(t, key)

	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "f.bin"), make([]byte, 100), 0o644); err != nil {
		t.Fatalf("writing file: %v", err)
	}
	regular.Scope = "/"
	regular.QuotaBytes = 1000
	if err := st.Users.Update(regular, "Scope", "QuotaBytes"); err != nil {
		t.Fatalf("updating user: %v", err)
	}

	rec := httptest.NewRecorder()
	handle(userUsageHandler, "", st, &settings.Server{Root: root}).
		ServeHTTP(rec, getUserUsageRequest(t, regular.ID, tokenForID(t, admin.ID, admin.Perm, key)))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, body=%q", rec.Code, rec.Body.String())
	}

	var got userUsageResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatalf("decoding: %v", err)
	}
	if got.UsedBytes != 100 || got.QuotaBytes != 1000 {
		t.Errorf("usage = %+v, want usedBytes=100 quotaBytes=1000", got)
	}
}

func TestUserUsageRejectsOtherUsersForNonAdmin(t *testing.T) {
	key := []byte("test-signing-key")
	st, admin, regular := adminAndRegularUserStorage(t, key)

	rec := httptest.NewRecorder()
	handle(userUsageHandler, "", st, &settings.Server{Root: t.TempDir()}).
		ServeHTTP(rec, getUserUsageRequest(t, admin.ID, tokenForID(t, regular.ID, users.Permissions{}, key)))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("VULNERABLE: non-admin read another user's usage, status = %d", rec.Code)
	}
}
