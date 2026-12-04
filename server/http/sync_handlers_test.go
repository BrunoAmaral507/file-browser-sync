package fbhttp

import (
	"context"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// noopEngine satisfies the small engineClient interface sync.Service needs,
// for tests that only exercise storage-backed listing and never actually
// call into a Syncthing sidecar.
type noopEngine struct{}

func (noopEngine) Client() (*http.Client, string)  { return http.DefaultClient, "http://unused" }
func (noopEngine) Status() syncthingmgr.Status     { return syncthingmgr.Status{} }
func (noopEngine) Restart(_ context.Context) error { return nil }
func (noopEngine) RecentLogs() []string            { return nil }
func (noopEngine) PollEvents(ctx context.Context, _ int64, _ time.Duration) ([]syncthingmgr.Event, error) {
	<-ctx.Done()
	return nil, ctx.Err()
}

func syncServiceStorage(t *testing.T, key []byte) (*storage.Storage, *fbsync.Service, uint) {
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
	user := &users.User{Username: "u", Password: "pw"}
	if err := st.Users.Save(user); err != nil {
		t.Fatalf("failed to save user: %v", err)
	}
	if err := st.Settings.Save(&settings.Settings{Key: key}); err != nil {
		t.Fatalf("failed to save settings: %v", err)
	}

	svc := fbsync.NewService(st.Sync, st.Users, t.TempDir(), false, noopEngine{})
	return st, svc, user.ID
}

// Regression: an owner with zero folders/devices must get back a JSON `[]`,
// never `null` — a Dart/JS client doing `as List` on the decoded body throws
// on null (found while building the desktop app's SyncApi.listDevices).
func TestSyncListsAreEmptyArraysNotNull(t *testing.T) {
	key := []byte("test-signing-key")
	st, svc, userID := syncServiceStorage(t, key)
	token := tokenForID(t, userID, users.Permissions{}, key)

	get := func(path string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(http.MethodGet, path, http.NoBody)
		req.Header.Set("X-Auth", token)
		rec := httptest.NewRecorder()
		handle(syncFoldersHandler(svc), "", st, &settings.Server{}).ServeHTTP(rec, req)
		return rec
	}

	if rec := get("/"); strings.TrimSpace(rec.Body.String()) != "[]" {
		t.Errorf("VULNERABLE: GET /api/sync/folders with none saved = %q, want \"[]\"", rec.Body.String())
	}

	getDevices := func() *httptest.ResponseRecorder {
		req, _ := http.NewRequest(http.MethodGet, "/", http.NoBody)
		req.Header.Set("X-Auth", token)
		rec := httptest.NewRecorder()
		handle(syncDevicesHandler(svc), "", st, &settings.Server{}).ServeHTTP(rec, req)
		return rec
	}
	if rec := getDevices(); strings.TrimSpace(rec.Body.String()) != "[]" {
		t.Errorf("VULNERABLE: GET /api/sync/devices with none saved = %q, want \"[]\"", rec.Body.String())
	}
}

// Regression: syncEventsHandler used to compute the owned-folder set once,
// at connection time, and never again — a folder created after a client
// opened its /api/sync/events connection never had its events forwarded
// until the client reconnected. syncOwnedFolderSet is what the ping-tick
// refresh (see syncEventsHandler) now re-calls periodically; this asserts
// that a fresh call picks up a folder saved directly to storage after the
// first call, without going through the (unavailable in this test) real
// Syncthing engine.
func TestSyncOwnedFolderSetPicksUpFolderSavedAfterFirstCall(t *testing.T) {
	key := []byte("test-signing-key")
	st, svc, userID := syncServiceStorage(t, key)

	owned, err := syncOwnedFolderSet(svc, userID)
	if err != nil {
		t.Fatalf("syncOwnedFolderSet: %v", err)
	}
	if len(owned) != 0 {
		t.Fatalf("owned = %v before any folder exists, want empty", owned)
	}

	folder := &fbsync.SyncFolder{
		ID:           "folder-1",
		OwnerUserID:  userID,
		STFolderID:   "st-folder-1",
		Label:        "Teste",
		PathRelative: "teste",
	}
	if err := st.Sync.ForUser(userID).SaveFolder(folder); err != nil {
		t.Fatalf("SaveFolder: %v", err)
	}

	owned, err = syncOwnedFolderSet(svc, userID)
	if err != nil {
		t.Fatalf("syncOwnedFolderSet (after save): %v", err)
	}
	if _, ok := owned["st-folder-1"]; !ok {
		t.Errorf("owned = %v after folder saved, want st-folder-1 present", owned)
	}
}

func TestSyncAuditAllIsAdminOnly(t *testing.T) {
	key := []byte("test-signing-key")
	st, svc, userID := syncServiceStorage(t, key)

	get := func(perm users.Permissions, query string) int {
		req, _ := http.NewRequest(http.MethodGet, "/"+query, http.NoBody)
		req.Header.Set("X-Auth", tokenForID(t, userID, perm, key))
		rec := httptest.NewRecorder()
		handle(syncAuditHandler(svc), "", st, &settings.Server{}).ServeHTTP(rec, req)
		return rec.Code
	}

	if code := get(users.Permissions{}, "?all=1"); code != http.StatusForbidden {
		t.Errorf("VULNERABLE: non-admin GET /api/sync/audit?all=1 = %d, want 403", code)
	}
	if code := get(users.Permissions{}, ""); code != http.StatusOK {
		t.Errorf("non-admin GET own audit = %d, want 200", code)
	}
}
