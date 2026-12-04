package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/asdine/storm/v3"
	"github.com/spf13/afero"

	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// quotaUserStorage mirrors scopedUserStorage but saves the user with a
// configured QuotaBytes, so /api/resources exercises the real quota check.
func quotaUserStorage(t *testing.T, userScope string, quotaBytes uint64, key []byte) *storage.Storage {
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
	perm := users.Permissions{Create: true, Modify: true}
	user := &users.User{Username: "u", Password: "pw", Perm: perm, QuotaBytes: quotaBytes}
	if err := st.Users.Save(user); err != nil {
		t.Fatalf("failed to save user: %v", err)
	}
	// The quota cache is keyed by user ID only (there is exactly one store per
	// live process in production). Test stores reuse IDs across tests within
	// the same test binary, so start each test with a clean cache for it.
	quota.Invalidate(user.ID)
	t.Cleanup(func() { quota.Invalidate(user.ID) })
	if err := st.Settings.Save(&settings.Settings{Key: key}); err != nil {
		t.Fatalf("failed to save settings: %v", err)
	}
	st.Users = &customFSUser{
		Store: st.Users,
		fs:    afero.NewBasePathFs(afero.NewOsFs(), userScope),
	}
	return st
}

func TestResourcePostRejectsUploadOverQuota(t *testing.T) {
	userScope := t.TempDir()
	key := []byte("test-signing-key")
	st := quotaUserStorage(t, userScope, 1000, key)
	signed := signToken(t, users.Permissions{Create: true, Modify: true}, key)
	route := handle(resourcePostHandler(diskcache.NewNoOp(), nil), "", st, &settings.Server{})

	post := func(path, body string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(http.MethodPost, path, strings.NewReader(body))
		req.ContentLength = int64(len(body))
		req.Header.Set("X-Auth", signed)
		rec := httptest.NewRecorder()
		route.ServeHTTP(rec, req)
		return rec
	}

	// Fits comfortably within the 1000-byte quota.
	if rec := post("/a.txt", strings.Repeat("x", 900)); rec.Code != http.StatusOK {
		t.Fatalf("expected first upload (900 bytes) to succeed, got %d body=%q", rec.Code, rec.Body.String())
	}

	// 900 already used; 200 more would push past the 1000-byte quota.
	rec := post("/b.txt", strings.Repeat("y", 200))
	if rec.Code != http.StatusInsufficientStorage {
		t.Fatalf("VULNERABLE: expected 507 over quota, got %d body=%q", rec.Code, rec.Body.String())
	}
	// How far over, for the web's message.
	if got := rec.Header().Get("X-Quota-Needed"); got != "200" {
		t.Errorf("X-Quota-Needed = %q, want 200", got)
	}
	if got := rec.Header().Get("X-Quota-Available"); got != "100" {
		t.Errorf("X-Quota-Available = %q, want 100", got)
	}
	if got := rec.Header().Get("X-Quota-Limit"); got != "1000" {
		t.Errorf("X-Quota-Limit = %q, want 1000", got)
	}
	if _, err := os.Stat(filepath.Join(userScope, "b.txt")); err == nil {
		t.Errorf("VULNERABLE: over-quota file was written to disk despite the rejection")
	}
}

func TestResourcePostOverwriteAccountsForReplacedSize(t *testing.T) {
	userScope := t.TempDir()
	key := []byte("test-signing-key")
	st := quotaUserStorage(t, userScope, 1000, key)
	signed := signToken(t, users.Permissions{Create: true, Modify: true}, key)
	route := handle(resourcePostHandler(diskcache.NewNoOp(), nil), "", st, &settings.Server{})

	post := func(path, body, query string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(http.MethodPost, path+query, strings.NewReader(body))
		req.ContentLength = int64(len(body))
		req.Header.Set("X-Auth", signed)
		rec := httptest.NewRecorder()
		route.ServeHTTP(rec, req)
		return rec
	}

	if rec := post("/a.txt", strings.Repeat("x", 900), ""); rec.Code != http.StatusOK {
		t.Fatalf("initial upload: expected 200, got %d body=%q", rec.Code, rec.Body.String())
	}
	quota.Invalidate(1)

	// Re-saving the SAME file at the same size must not be rejected as "over
	// quota" just because usage briefly looks like existing+incoming before
	// accounting for the bytes this same write frees.
	rec := post("/a.txt", strings.Repeat("z", 900), "?override=true")
	if rec.Code != http.StatusOK {
		t.Fatalf("expected same-size overwrite at quota to succeed, got %d body=%q", rec.Code, rec.Body.String())
	}
}

// A user without a quota sees what their own files use — never the server
// disk's size nor how full it is (everyone's files): Total 0, Disk false.
func TestDiskUsageWithoutQuotaIsTheUsersOwn(t *testing.T) {
	userScope := t.TempDir()
	if err := os.WriteFile(filepath.Join(userScope, "a.txt"), []byte(strings.Repeat("x", 700)), 0o644); err != nil {
		t.Fatal(err)
	}
	key := []byte("test-signing-key")
	st := quotaUserStorage(t, userScope, 0, key)
	signed := signToken(t, users.Permissions{Create: true, Modify: true}, key)
	req, _ := http.NewRequest(http.MethodGet, "/", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(diskUsage, "", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body.String())
	}
	body := rec.Body.String()
	if !strings.Contains(body, `"total":0`) || !strings.Contains(body, `"used":700`) || strings.Contains(body, "disk") {
		t.Fatalf("want the user's own 700 bytes and no disk figures, got %s", body)
	}
}
