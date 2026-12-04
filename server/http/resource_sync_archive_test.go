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
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// archiveTestFixture wires a *fbsync.Service to the exact same storage and
// on-disk scope a resource handler test already uses (scopedUserStorage),
// with one SyncFolder ("fotos", user ID 1 — signToken's fixed ID) registered
// directly in storage — no Syncthing engine, no REST calls: ArchiveBeforeWrite
// never needs one (see versionarchive.go).
func archiveTestFixture(t *testing.T, versionsToKeep int) (userScope string, st *storage.Storage, syncService *fbsync.Service, signed string) {
	t.Helper()
	userScope = t.TempDir()
	if err := os.MkdirAll(filepath.Join(userScope, "fotos"), 0o755); err != nil {
		t.Fatal(err)
	}

	key := []byte("test-signing-key")
	perm := users.Permissions{Create: true, Modify: true, Delete: true, Rename: true, Download: true}

	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatalf("storm.Open: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })

	boltSt, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatalf("bolt.NewStorage: %v", err)
	}
	st = boltSt
	if err := st.Users.Save(&users.User{Username: "u", Password: "pw", Perm: perm}); err != nil {
		t.Fatalf("saving user: %v", err)
	}
	if err := st.Settings.Save(&settings.Settings{Key: key}); err != nil {
		t.Fatalf("saving settings: %v", err)
	}
	st.Users = &customFSUser{
		Store: st.Users,
		fs:    afero.NewBasePathFs(afero.NewOsFs(), userScope),
	}

	syncService = fbsync.NewService(st.Sync, st.Users, userScope, false, nil)
	if err := st.Sync.ForUser(1).SaveFolder(&fbsync.SyncFolder{
		ID:             "f1",
		OwnerUserID:    1,
		STFolderID:     "f1-st",
		Label:          "Fotos",
		PathRelative:   "fotos",
		Mode:           fbsync.ModeBidirectional,
		VersionsToKeep: versionsToKeep,
	}); err != nil {
		t.Fatalf("SaveFolder: %v", err)
	}

	return userScope, st, syncService, signToken(t, perm, key)
}

// versionFileIn returns the archived version's content for a file inside a
// SyncFolder's .stversions, or "" if none exists yet.
func versionFileIn(t *testing.T, absFolderRoot, baseName string) (found bool, content string) {
	t.Helper()
	versionsDir := filepath.Join(absFolderRoot, ".stversions")
	entries, err := os.ReadDir(versionsDir)
	if os.IsNotExist(err) {
		return false, ""
	}
	if err != nil {
		t.Fatalf("ReadDir: %v", err)
	}
	for _, e := range entries {
		if strings.HasPrefix(e.Name(), baseName+"~") {
			b, readErr := os.ReadFile(filepath.Join(versionsDir, e.Name()))
			if readErr != nil {
				t.Fatalf("ReadFile: %v", readErr)
			}
			return true, string(b)
		}
	}
	return false, ""
}

func TestResourceDeleteArchivesSyncedFileBeforeRemoving(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	filePath := filepath.Join(userScope, "fotos", "ferias.txt")
	if err := os.WriteFile(filePath, []byte("conteudo original"), 0o644); err != nil {
		t.Fatal(err)
	}

	req, _ := http.NewRequest(http.MethodDelete, "/fotos/ferias.txt", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourceDeleteHandler(diskcache.NewNoOp(), syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code != http.StatusNoContent {
		t.Fatalf("DELETE status = %d, body = %q", rec.Code, rec.Body.String())
	}
	if _, err := os.Stat(filePath); !os.IsNotExist(err) {
		t.Fatalf("file should be gone from its original path, stat err = %v", err)
	}

	// This is the assertion that fails without ArchiveBeforeWrite wired into
	// resourceDeleteHandler: the file would simply be gone, no trace at all.
	found, content := versionFileIn(t, filepath.Join(userScope, "fotos"), "ferias")
	if !found {
		t.Fatalf("VULNERABLE: deleting a file inside a SyncFolder via the web API left no recoverable version in .stversions")
	}
	if content != "conteudo original" {
		t.Errorf("archived content = %q, want %q", content, "conteudo original")
	}
}

func TestResourcePostOverrideArchivesSyncedFileBeforeOverwriting(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	filePath := filepath.Join(userScope, "fotos", "ferias.txt")
	if err := os.WriteFile(filePath, []byte("conteudo original"), 0o644); err != nil {
		t.Fatal(err)
	}

	req, _ := http.NewRequest(http.MethodPost, "/fotos/ferias.txt?override=true", strings.NewReader("conteudo novo"))
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourcePostHandler(diskcache.NewNoOp(), syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code >= 300 {
		t.Fatalf("POST override status = %d, body = %q", rec.Code, rec.Body.String())
	}

	got, err := os.ReadFile(filePath)
	if err != nil {
		t.Fatalf("ReadFile: %v", err)
	}
	if string(got) != "conteudo novo" {
		t.Errorf("live file content = %q, want the new content", got)
	}

	found, content := versionFileIn(t, filepath.Join(userScope, "fotos"), "ferias")
	if !found {
		t.Fatalf("VULNERABLE: overwriting a synced file via POST ?override=true left no recoverable version of the original in .stversions")
	}
	if content != "conteudo original" {
		t.Errorf("archived content = %q, want the ORIGINAL content", content)
	}
}

func TestResourcePutArchivesSyncedFileBeforeOverwriting(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	filePath := filepath.Join(userScope, "fotos", "ferias.txt")
	if err := os.WriteFile(filePath, []byte("conteudo original"), 0o644); err != nil {
		t.Fatal(err)
	}

	req, _ := http.NewRequest(http.MethodPut, "/fotos/ferias.txt", strings.NewReader("conteudo editado"))
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourcePutHandler(syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code >= 300 {
		t.Fatalf("PUT status = %d, body = %q", rec.Code, rec.Body.String())
	}

	found, content := versionFileIn(t, filepath.Join(userScope, "fotos"), "ferias")
	if !found {
		t.Fatalf("VULNERABLE: saving over a synced file via PUT left no recoverable version of the original in .stversions")
	}
	if content != "conteudo original" {
		t.Errorf("archived content = %q, want the ORIGINAL content", content)
	}
}

func TestResourcePatchCopyOverrideArchivesSyncedDestinationBeforeOverwriting(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	dstPath := filepath.Join(userScope, "fotos", "ferias.txt")
	if err := os.WriteFile(dstPath, []byte("conteudo original"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(userScope, "fotos", "origem.txt"), []byte("conteudo novo"), 0o644); err != nil {
		t.Fatal(err)
	}

	req, _ := http.NewRequest(http.MethodPatch, "/fotos/origem.txt?action=copy&destination=%2Ffotos%2Fferias.txt&override=true", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourcePatchHandler(diskcache.NewNoOp(), syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code >= 300 {
		t.Fatalf("PATCH copy override status = %d, body = %q", rec.Code, rec.Body.String())
	}

	got, err := os.ReadFile(dstPath)
	if err != nil {
		t.Fatalf("ReadFile: %v", err)
	}
	if string(got) != "conteudo novo" {
		t.Errorf("live destination content = %q, want the copied content", got)
	}

	found, content := versionFileIn(t, filepath.Join(userScope, "fotos"), "ferias")
	if !found {
		t.Fatalf("VULNERABLE: copying over a synced file via PATCH ?override=true left no recoverable version of the original in .stversions")
	}
	if content != "conteudo original" {
		t.Errorf("archived content = %q, want the ORIGINAL content", content)
	}
}

func TestTusOverrideArchivesSyncedFileBeforeReplacing(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	filePath := filepath.Join(userScope, "fotos", "ferias.txt")
	if err := os.WriteFile(filePath, []byte("conteudo original"), 0o644); err != nil {
		t.Fatal(err)
	}

	cache := newMemoryUploadCache()
	t.Cleanup(cache.Close)

	req, _ := http.NewRequest(http.MethodPost, "/fotos/ferias.txt?override=true", http.NoBody)
	req.Header.Set("X-Auth", signed)
	req.Header.Set("Upload-Length", "13")
	rec := httptest.NewRecorder()
	handle(tusPostHandler(cache, syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code >= 300 {
		t.Fatalf("TUS POST override status = %d, body = %q", rec.Code, rec.Body.String())
	}

	// The upload goes to a hidden temp file: the original stays whole
	// while the bytes arrive...
	if got, _ := os.ReadFile(filePath); string(got) != "conteudo original" {
		t.Fatalf("VULNERABLE: starting a TUS upload with ?override=true changed the synced file: %q", got)
	}
	// ...and becomes a version only when the last byte is in.
	preq, _ := http.NewRequest(http.MethodPatch, "/fotos/ferias.txt", strings.NewReader("conteudo novo"))
	preq.Header.Set("X-Auth", signed)
	preq.Header.Set("Content-Type", "application/offset+octet-stream")
	preq.Header.Set("Upload-Offset", "0")
	prec := httptest.NewRecorder()
	handle(tusPatchHandler(cache, syncService), "", st, &settings.Server{}).ServeHTTP(prec, preq)
	if prec.Code != http.StatusNoContent {
		t.Fatalf("TUS PATCH status = %d, body = %q", prec.Code, prec.Body.String())
	}
	found, content := versionFileIn(t, filepath.Join(userScope, "fotos"), "ferias")
	if !found {
		t.Fatalf("VULNERABLE: completing a TUS upload with ?override=true replaced a synced file with no recoverable version in .stversions")
	}
	if content != "conteudo original" {
		t.Errorf("archived content = %q, want the ORIGINAL content", content)
	}
	if got, _ := os.ReadFile(filePath); string(got) != "conteudo novo" {
		t.Errorf("file content = %q, want the uploaded one", got)
	}
}

// With the quota nearly full, overwriting a synced file with a same-size
// one used to pass ("no net new bytes") while the replaced content stayed as
// a version — pushing the user past the quota. It now needs room for the
// whole new file and says why when there is none; outside synced folders
// (no version kept) the size difference is still all that counts.
func TestPutInSyncedFolderNeedsRoomForTheVersion(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	synced := filepath.Join(userScope, "fotos", "a.txt")
	plain := filepath.Join(userScope, "b.txt")
	if err := os.WriteFile(synced, []byte(strings.Repeat("a", 600)), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(plain, []byte(strings.Repeat("b", 300)), 0o644); err != nil {
		t.Fatal(err)
	}
	u, err := st.Users.Get("", false, uint(1))
	if err != nil {
		t.Fatal(err)
	}
	u.QuotaBytes = 1000 // 900 used
	if err := st.Users.Update(u, "QuotaBytes"); err != nil {
		t.Fatal(err)
	}
	quota.Invalidate(1)

	put := func(path, body string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(http.MethodPut, path, strings.NewReader(body))
		req.Header.Set("X-Auth", signed)
		rec := httptest.NewRecorder()
		handle(resourcePutHandler(syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)
		return rec
	}

	rec := put("/fotos/a.txt", strings.Repeat("A", 600))
	if rec.Code != http.StatusInsufficientStorage {
		t.Fatalf("synced overwrite with no room for the version: status %d, want 507", rec.Code)
	}
	if got := rec.Header().Get("X-Quota-Reason"); got != quota.ReasonVersion {
		t.Errorf("X-Quota-Reason = %q, want %q", got, quota.ReasonVersion)
	}
	if b, _ := os.ReadFile(synced); string(b) != strings.Repeat("a", 600) {
		t.Error("the refused overwrite changed the file")
	}

	if rec := put("/b.txt", strings.Repeat("B", 300)); rec.Code != http.StatusOK {
		t.Fatalf("same-size overwrite outside synced folders: status %d, want 200", rec.Code)
	}
}

// overQuotaFixture: a synced folder with one 600-byte file and a 1000-byte
// quota, so any overwrite that has to keep the old content as a version is
// refused. The point of the two tests below is what the refusal leaves
// behind: archiving MOVES the file into .stversions, so a check that runs
// after it takes the original away and puts nothing back — and inside a
// synced folder that deletion reaches every paired device.
func overQuotaFixture(t *testing.T) (userScope string, st *storage.Storage, syncService *fbsync.Service, signed string) {
	t.Helper()
	userScope, st, syncService, signed = archiveTestFixture(t, 5)
	u, err := st.Users.Get("", false, uint(1))
	if err != nil {
		t.Fatal(err)
	}
	u.QuotaBytes = 1000
	if err := st.Users.Update(u, "QuotaBytes"); err != nil {
		t.Fatal(err)
	}
	quota.Invalidate(1)
	return userScope, st, syncService, signed
}

func TestPostOverQuotaLeavesTheFileItWouldReplace(t *testing.T) {
	userScope, st, syncService, signed := overQuotaFixture(t)
	synced := filepath.Join(userScope, "fotos", "a.txt")
	if err := os.WriteFile(synced, []byte(strings.Repeat("a", 600)), 0o644); err != nil {
		t.Fatal(err)
	}

	req, _ := http.NewRequest(http.MethodPost, "/fotos/a.txt?override=true", strings.NewReader(strings.Repeat("A", 600)))
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourcePostHandler(diskcache.NewNoOp(), syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code != http.StatusInsufficientStorage {
		t.Fatalf("POST over quota: status %d, want 507", rec.Code)
	}
	got, err := os.ReadFile(synced)
	if err != nil {
		t.Fatalf("the refused upload took the file away: %v", err)
	}
	if string(got) != strings.Repeat("a", 600) {
		t.Errorf("file content = %q, want the untouched original", got)
	}
	if found, _ := versionFileIn(t, filepath.Join(userScope, "fotos"), "a"); found {
		t.Error("the refused upload archived a version of a file it never replaced")
	}
}

func TestPatchCopyOverQuotaLeavesTheDestination(t *testing.T) {
	userScope, st, syncService, signed := overQuotaFixture(t)
	dst := filepath.Join(userScope, "fotos", "dst.txt")
	if err := os.WriteFile(dst, []byte(strings.Repeat("d", 600)), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(userScope, "src.txt"), []byte(strings.Repeat("s", 300)), 0o644); err != nil {
		t.Fatal(err)
	}

	req, _ := http.NewRequest(http.MethodPatch,
		"/src.txt?action=copy&destination=%2Ffotos%2Fdst.txt&override=true", nil)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourcePatchHandler(diskcache.NewNoOp(), syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)

	if rec.Code != http.StatusInsufficientStorage {
		t.Fatalf("copy over quota: status %d, want 507", rec.Code)
	}
	got, err := os.ReadFile(dst)
	if err != nil {
		t.Fatalf("the refused copy took the destination away: %v", err)
	}
	if string(got) != strings.Repeat("d", 600) {
		t.Errorf("destination content = %q, want the untouched original", got)
	}
}

// Starting the same resumable upload again must not be refused for space
// the first attempt is still counted as using: the cache entry is simply
// replaced, so nothing ever gave that first reservation back.
func TestTusRestartingTheSameUploadIsNotRefused(t *testing.T) {
	_, st, syncService, signed := overQuotaFixture(t)
	cache := newMemoryUploadCache()
	t.Cleanup(cache.Close)

	post := func() int {
		req, _ := http.NewRequest(http.MethodPost, "/fotos/grande.bin", nil)
		req.Header.Set("X-Auth", signed)
		req.Header.Set("Upload-Length", "600")
		rec := httptest.NewRecorder()
		handle(tusPostHandler(cache, syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)
		return rec.Code
	}

	if code := post(); code != http.StatusCreated {
		t.Fatalf("first POST: status %d, want 201", code)
	}
	if code := post(); code != http.StatusCreated {
		t.Fatalf("restarting the same 600-byte upload: status %d, want 201", code)
	}
}
