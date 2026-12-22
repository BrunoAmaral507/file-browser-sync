package sync_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"sync"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// testBinaryPath mirrors syncthingmgr's own test helper: skip instead of
// fail when scripts/build-syncthing.sh hasn't been run yet.
func testBinaryPath(t *testing.T) string {
	t.Helper()
	name := "syncthing"
	if runtime.GOOS == "windows" {
		name = "syncthing.exe"
	}
	path := filepath.Join("..", "..", "dist", "syncthing", runtime.GOOS+"-"+runtime.GOARCH, name)
	abs, err := filepath.Abs(path)
	if err != nil {
		t.Fatalf("resolving binary path: %v", err)
	}
	if _, err := os.Stat(abs); err != nil {
		t.Skipf("syncthing binary not built (run scripts/build-syncthing.sh first): %v", err)
	}
	return abs
}

func newRunningEngine(t *testing.T) *syncthingmgr.Engine {
	t.Helper()
	e, err := syncthingmgr.New(syncthingmgr.Options{BinaryPath: testBinaryPath(t), HomeDir: t.TempDir()})
	if err != nil {
		t.Fatalf("syncthingmgr.New: %v", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if err := e.Start(ctx); err != nil {
		t.Fatalf("engine.Start: %v", err)
	}
	t.Cleanup(func() { _ = e.Stop() })
	return e
}

// deviceID queries an engine's own Syncthing device ID via its REST API —
// the same value a real desktop app would present when pairing.
func deviceID(t *testing.T, e *syncthingmgr.Engine) string {
	t.Helper()
	client, baseURL := e.Client()
	req, _ := http.NewRequest(http.MethodGet, baseURL+"/rest/system/status", nil)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("GET /rest/system/status: %v", err)
	}
	defer resp.Body.Close()
	var status struct {
		MyID string `json:"myID"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&status); err != nil {
		t.Fatalf("decoding status: %v", err)
	}
	if status.MyID == "" {
		t.Fatal("empty myID in status response")
	}
	return status.MyID
}

// stFolderConfig fetches a folder's config straight from the Syncthing
// sidecar (not through our Service/API) — the ground truth for asserting
// that Service.CreateFolder actually registered what it claims to.
type stFolderConfig struct {
	ID     string `json:"id"`
	Label  string `json:"label"`
	Path   string `json:"path"`
	Type   string `json:"type"`
	Paused bool   `json:"paused"`

	MaxIncomingBytes int64 `json:"maxIncomingBytes"`

	Devices []struct {
		DeviceID string `json:"deviceID"`
	} `json:"devices"`
	Versioning struct {
		Type   string            `json:"type"`
		Params map[string]string `json:"params"`
	} `json:"versioning"`
	MaxConflicts    int     `json:"maxConflicts"`
	IgnoreDelete    bool    `json:"ignoreDelete"`
	FSWatcherDelayS float64 `json:"fsWatcherDelayS"`
}

// getSTIgnores asks the real Syncthing sidecar for stFolderID's current
// .stignore pattern lines — ground truth for the ignore-patterns tests,
// same spirit as getSTFolder.
func getSTIgnores(t *testing.T, e *syncthingmgr.Engine, stFolderID string) []string {
	t.Helper()
	client, baseURL := e.Client()
	req, _ := http.NewRequest(http.MethodGet, baseURL+"/rest/db/ignores?folder="+stFolderID, nil)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("GET ignores: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("GET ignores: status %d", resp.StatusCode)
	}
	var body struct {
		Ignore []string `json:"ignore"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&body); err != nil {
		t.Fatalf("decoding ignores: %v", err)
	}
	return body.Ignore
}

func getSTFolder(t *testing.T, e *syncthingmgr.Engine, stFolderID string) (*stFolderConfig, int) {
	t.Helper()
	client, baseURL := e.Client()
	req, _ := http.NewRequest(http.MethodGet, baseURL+"/rest/config/folders/"+stFolderID, nil)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("GET folder config: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, resp.StatusCode
	}
	var cfg stFolderConfig
	if err := json.NewDecoder(resp.Body).Decode(&cfg); err != nil {
		t.Fatalf("decoding folder config: %v", err)
	}
	return &cfg, resp.StatusCode
}

// newTestService builds a Service backed by a fresh bbolt store and a single
// user scoped to userScope, wired to engine.
func newTestService(t *testing.T, engine *syncthingmgr.Engine, userScope string) (*fbsync.Service, uint) {
	t.Helper()
	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatalf("storm.Open: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })

	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatalf("bolt.NewStorage: %v", err)
	}

	user := &users.User{Username: "u", Password: "pw", Scope: "."}
	if err := st.Users.Save(user); err != nil {
		t.Fatalf("saving user: %v", err)
	}

	svc := fbsync.NewService(st.Sync, st.Users, userScope, false, engine)
	return svc, user.ID
}

func TestCreateFolderRegistersWithSyncthingAndCreatesMarker(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Fotos", "fotos", fbsync.ModeSendOnly, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	if folder.OwnerUserID != userID {
		t.Errorf("OwnerUserID = %d, want %d", folder.OwnerUserID, userID)
	}

	absPath := filepath.Join(userScope, "fotos")
	if !fbsync.FolderMarkerPresent(absPath) {
		t.Errorf("VULNERABLE: .stfolder marker missing at %s after CreateFolder", absPath)
	}

	// Ground truth: ask the real Syncthing sidecar, not our own storage.
	cfg, status := getSTFolder(t, engine, folder.STFolderID)
	if status != http.StatusOK {
		t.Fatalf("Syncthing does not know about the folder it was told to register: status %d", status)
	}
	if cfg.Path != absPath {
		t.Errorf("Syncthing folder path = %q, want %q", cfg.Path, absPath)
	}
	if cfg.Type != "sendonly" {
		t.Errorf("Syncthing folder type = %q, want sendonly (from ModeSendOnly)", cfg.Type)
	}

	// The public ID must never equal the internal Syncthing folder ID.
	if folder.ID == folder.STFolderID {
		t.Errorf("public SyncFolder.ID must not equal the internal Syncthing folder ID")
	}
}

// Two accounts can reach the same directory (an admin whose scope is the
// whole disk): the second one to sync it, or anything in or around it, is
// refused — and nothing is created on disk by the refusal.
func TestCreateFolderRefusesAnotherAccountsFolder(t *testing.T) {
	engine := newRunningEngine(t)
	root := t.TempDir()
	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatal(err)
	}
	admin := &users.User{Username: "admin", Password: "pw", Scope: "/"}
	maria := &users.User{Username: "maria", Password: "pw", Scope: "/users/maria"}
	for _, u := range []*users.User{admin, maria} {
		if err := st.Users.Save(u); err != nil {
			t.Fatal(err)
		}
	}
	svc := fbsync.NewService(st.Sync, st.Users, root, false, engine)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	create := func(id uint, p string) error {
		_, err := svc.CreateFolder(ctx, id, "x", p, fbsync.ModeBidirectional, 0, 0, false)
		return err
	}
	if err := create(maria.ID, "/Fotos"); err != nil {
		t.Fatal(err)
	}
	for _, p := range []string{"/users/maria/Fotos", "/users/maria/Fotos/2026", "/users/maria", "/"} {
		if err := create(admin.ID, p); !errors.Is(err, fbsync.ErrFolderOverlap) {
			t.Errorf("admin %s: want ErrFolderOverlap, got %v", p, err)
		}
	}
	if _, err := os.Stat(filepath.Join(root, "users/maria/Fotos/2026")); !os.IsNotExist(err) {
		t.Error("a refused folder was created on disk")
	}
	if err := create(maria.ID, "/Fotos"); !errors.Is(err, fbsync.ErrFolderOverlap) {
		t.Errorf("the same folder twice: got %v", err)
	}
	// Similar name, not inside; and through a symlink, the same place.
	if err := create(admin.ID, "/users/maria/Fotos 2"); err != nil {
		t.Errorf("sibling refused: %v", err)
	}
	if err := os.Symlink(filepath.Join(root, "users/maria"), filepath.Join(root, "atalho")); err != nil {
		t.Skip("no symlinks here")
	}
	if err := create(admin.ID, "/atalho/Fotos/nova"); !errors.Is(err, fbsync.ErrFolderOverlap) {
		t.Errorf("through a symlink: got %v", err)
	}
}

func TestCreateFolderRejectsPathEscape(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	_, err := svc.CreateFolder(ctx, userID, "Escape", "../../etc", fbsync.ModeBidirectional, 0, 0, false)
	if err == nil {
		t.Fatal("VULNERABLE: CreateFolder accepted a path escaping the user's scope")
	}
}

// The retention policy, not the request, decides how a folder versions:
// keep per file, and cleanoutDays for an age limit.
func TestCreateFolderAppliesRetentionPolicy(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)
	svc.SetRetentionDefault(func() *retention.Policy {
		return &retention.Policy{KeepPerFile: 10, MaxAgeDays: 30, CountsTowardQuota: true}
	})

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 3, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	if folder.VersionsToKeep != 10 {
		t.Errorf("VersionsToKeep = %d, want the policy's 10 (the request's 3 no longer decides)", folder.VersionsToKeep)
	}

	cfg, status := getSTFolder(t, engine, folder.STFolderID)
	if status != http.StatusOK {
		t.Fatalf("Syncthing does not know about the folder: status %d", status)
	}
	if cfg.Versioning.Params["keep"] != "10" {
		t.Errorf("Syncthing versioning keep = %q, want %q", cfg.Versioning.Params["keep"], "10")
	}
	if cfg.Versioning.Params["cleanoutDays"] != "30" {
		t.Errorf("Syncthing versioning cleanoutDays = %q, want %q", cfg.Versioning.Params["cleanoutDays"], "30")
	}
}

func TestCreateFolderNormalizesNonPositiveVersionsToKeep(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	if folder.VersionsToKeep != 5 {
		t.Errorf("VersionsToKeep = %d, want the default 5 for a non-positive input", folder.VersionsToKeep)
	}
	if folder.MaxConflicts != 10 {
		t.Errorf("MaxConflicts = %d, want the default 10 for a non-positive input", folder.MaxConflicts)
	}
}

func TestCreateFolderAppliesCustomMaxConflictsAndIgnoreDelete(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 2, true)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	if folder.MaxConflicts != 2 {
		t.Errorf("MaxConflicts = %d, want 2", folder.MaxConflicts)
	}
	if !folder.IgnoreDelete {
		t.Error("IgnoreDelete = false, want true")
	}

	cfg, status := getSTFolder(t, engine, folder.STFolderID)
	if status != http.StatusOK {
		t.Fatalf("Syncthing does not know about the folder: status %d", status)
	}
	if cfg.MaxConflicts != 2 {
		t.Errorf("Syncthing maxConflicts = %d, want 2", cfg.MaxConflicts)
	}
	if !cfg.IgnoreDelete {
		t.Error("Syncthing ignoreDelete = false, want true")
	}
	// Changes made on the server (web deletes, edits) reach the devices in
	// seconds, not after Syncthing's default 10 s watcher delay.
	if cfg.FSWatcherDelayS != 2 {
		t.Errorf("Syncthing fsWatcherDelayS = %v, want 2", cfg.FSWatcherDelayS)
	}
}

func TestSetFolderSettingsUpdatesSyncthingAndStorage(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	updated, err := svc.SetFolderSettings(ctx, userID, folder.ID, 20, 3, true)
	if err != nil {
		t.Fatalf("SetFolderSettings: %v", err)
	}
	if updated.VersionsToKeep != 5 {
		t.Errorf("VersionsToKeep = %d, want the policy's 5 (a folder no longer sets its own)", updated.VersionsToKeep)
	}
	if updated.MaxConflicts != 3 {
		t.Errorf("MaxConflicts = %d, want 3", updated.MaxConflicts)
	}
	if !updated.IgnoreDelete {
		t.Error("IgnoreDelete = false, want true")
	}

	cfg, status := getSTFolder(t, engine, folder.STFolderID)
	if status != http.StatusOK {
		t.Fatalf("Syncthing does not know about the folder: status %d", status)
	}
	if cfg.Versioning.Params["keep"] != "5" {
		t.Errorf("Syncthing versioning keep = %q, want %q", cfg.Versioning.Params["keep"], "5")
	}
	if cfg.MaxConflicts != 3 {
		t.Errorf("Syncthing maxConflicts = %d, want 3", cfg.MaxConflicts)
	}
	if !cfg.IgnoreDelete {
		t.Error("Syncthing ignoreDelete = false, want true")
	}

	stored, err := svc.GetFolder(userID, folder.ID)
	if err != nil {
		t.Fatalf("GetFolder: %v", err)
	}
	if stored.VersionsToKeep != 5 || stored.MaxConflicts != 3 || !stored.IgnoreDelete {
		t.Errorf("stored settings = %+v, want VersionsToKeep=5 (policy) MaxConflicts=3 IgnoreDelete=true", stored)
	}
}

// TestSetFolderSettingsAllowsExplicitZeroMaxConflicts confirms MaxConflicts
// is applied as-is by SetFolderSettings (unlike VersionsToKeep, 0 is a real
// Syncthing value here — "create no conflict copies at all" — so it must
// never be silently normalized away on an explicit later edit).
func TestSetFolderSettingsAllowsExplicitZeroMaxConflicts(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	updated, err := svc.SetFolderSettings(ctx, userID, folder.ID, 0, 0, false)
	if err != nil {
		t.Fatalf("SetFolderSettings: %v", err)
	}
	if updated.MaxConflicts != 0 {
		t.Errorf("MaxConflicts = %d, want 0 (explicit choice must not be normalized)", updated.MaxConflicts)
	}

	cfg, status := getSTFolder(t, engine, folder.STFolderID)
	if status != http.StatusOK {
		t.Fatalf("Syncthing does not know about the folder: status %d", status)
	}
	if cfg.MaxConflicts != 0 {
		t.Errorf("Syncthing maxConflicts = %d, want 0", cfg.MaxConflicts)
	}
}

func TestSetIgnorePatternsRoundTripsThroughSyncthing(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	patterns := []string{"*.tmp", "node_modules"}
	if err := svc.SetIgnorePatterns(ctx, userID, folder.ID, patterns); err != nil {
		t.Fatalf("SetIgnorePatterns: %v", err)
	}

	// Ground truth: ask the real Syncthing sidecar, not our own round-trip.
	got := getSTIgnores(t, engine, folder.STFolderID)
	if len(got) != len(patterns) {
		t.Fatalf("Syncthing ignores = %v, want %v", got, patterns)
	}
	for i, p := range patterns {
		if got[i] != p {
			t.Errorf("Syncthing ignores[%d] = %q, want %q", i, got[i], p)
		}
	}

	listed, err := svc.ListIgnorePatterns(ctx, userID, folder.ID)
	if err != nil {
		t.Fatalf("ListIgnorePatterns: %v", err)
	}
	if len(listed) != len(patterns) {
		t.Fatalf("ListIgnorePatterns = %v, want %v", listed, patterns)
	}
}

func TestListConflictsFindsMarkedFiles(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	absPath := filepath.Join(userScope, "docs")
	clean := filepath.Join(absPath, "report.txt")
	if err := os.WriteFile(clean, []byte("v1"), 0o644); err != nil {
		t.Fatalf("writing clean file: %v", err)
	}
	conflict := filepath.Join(absPath, "report.sync-conflict-20260101-120000-ABCDEFG.txt")
	if err := os.WriteFile(conflict, []byte("v2"), 0o644); err != nil {
		t.Fatalf("writing conflict file: %v", err)
	}
	nested := filepath.Join(absPath, "sub")
	if err := os.MkdirAll(nested, 0o755); err != nil {
		t.Fatalf("mkdir nested: %v", err)
	}
	nestedConflict := filepath.Join(nested, "notes.sync-conflict-20260101-120000-ABCDEFG.md")
	if err := os.WriteFile(nestedConflict, []byte("v2"), 0o644); err != nil {
		t.Fatalf("writing nested conflict file: %v", err)
	}

	conflicts, err := svc.ListConflicts(userID, folder.ID)
	if err != nil {
		t.Fatalf("ListConflicts: %v", err)
	}

	want := map[string]bool{
		"report.sync-conflict-20260101-120000-ABCDEFG.txt":   true,
		"sub/notes.sync-conflict-20260101-120000-ABCDEFG.md": true,
	}
	if len(conflicts) != len(want) {
		t.Fatalf("ListConflicts = %v, want exactly %v", conflicts, want)
	}
	for _, c := range conflicts {
		if !want[c] {
			t.Errorf("unexpected entry %q in conflicts list", c)
		}
	}
}

func TestResolveConflictKeepPromotesConflictCopy(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	absPath := filepath.Join(userScope, "docs")
	original := filepath.Join(absPath, "report.txt")
	if err := os.WriteFile(original, []byte("v1"), 0o644); err != nil {
		t.Fatalf("writing original file: %v", err)
	}
	conflictRel := "report.sync-conflict-20260101-120000-ABCDEFG.txt"
	if err := os.WriteFile(filepath.Join(absPath, conflictRel), []byte("v2"), 0o644); err != nil {
		t.Fatalf("writing conflict file: %v", err)
	}

	if err := svc.ResolveConflict(userID, folder.ID, conflictRel, fbsync.ConflictActionKeep); err != nil {
		t.Fatalf("ResolveConflict: %v", err)
	}

	if _, err := os.Stat(filepath.Join(absPath, conflictRel)); !os.IsNotExist(err) {
		t.Errorf("conflict copy should be gone, stat err = %v", err)
	}
	got, err := os.ReadFile(original)
	if err != nil {
		t.Fatalf("reading original after resolve: %v", err)
	}
	if string(got) != "v2" {
		t.Errorf("original content = %q, want the conflict copy's content %q", got, "v2")
	}
	// The replaced original must survive as a version, not be destroyed.
	assertSingleArchivedVersion(t, absPath, "report~*.txt", "v1")
}

func TestResolveConflictDiscardRemovesConflictCopy(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	absPath := filepath.Join(userScope, "docs")
	original := filepath.Join(absPath, "report.txt")
	if err := os.WriteFile(original, []byte("v1"), 0o644); err != nil {
		t.Fatalf("writing original file: %v", err)
	}
	conflictRel := "report.sync-conflict-20260101-120000-ABCDEFG.txt"
	if err := os.WriteFile(filepath.Join(absPath, conflictRel), []byte("v2"), 0o644); err != nil {
		t.Fatalf("writing conflict file: %v", err)
	}

	if err := svc.ResolveConflict(userID, folder.ID, conflictRel, fbsync.ConflictActionDiscard); err != nil {
		t.Fatalf("ResolveConflict: %v", err)
	}

	if _, err := os.Stat(filepath.Join(absPath, conflictRel)); !os.IsNotExist(err) {
		t.Errorf("conflict copy should be gone, stat err = %v", err)
	}
	got, err := os.ReadFile(original)
	if err != nil {
		t.Fatalf("reading original after resolve: %v", err)
	}
	if string(got) != "v1" {
		t.Errorf("original content = %q, want untouched %q", got, "v1")
	}
	// The discarded copy is archived as a version of the original file…
	assertSingleArchivedVersion(t, absPath, "report~*.txt", "v2")
	// …and is not reported as an open conflict again from inside .stversions.
	conflicts, err := svc.ListConflicts(userID, folder.ID)
	if err != nil {
		t.Fatalf("ListConflicts: %v", err)
	}
	if len(conflicts) != 0 {
		t.Errorf("ListConflicts after discard = %v, want none", conflicts)
	}
}

// "Deixar apagado" in the desktop app: the original was deleted after the
// conflict, and discarding its copy must land it in the Lixeira (a version
// whose original is gone), not lose it.
func TestResolveConflictDiscardWithDeletedOriginalGoesToTrash(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	absPath := filepath.Join(userScope, "docs")
	conflictRel := "save.sync-conflict-20260101-120000-ABCDEFG.db"
	if err := os.WriteFile(filepath.Join(absPath, conflictRel), []byte("old"), 0o644); err != nil {
		t.Fatalf("writing conflict file: %v", err)
	}

	if err := svc.ResolveConflict(userID, folder.ID, conflictRel, fbsync.ConflictActionDiscard); err != nil {
		t.Fatalf("ResolveConflict: %v", err)
	}
	if _, err := os.Stat(filepath.Join(absPath, conflictRel)); !os.IsNotExist(err) {
		t.Errorf("conflict copy should be gone, stat err = %v", err)
	}
	if _, err := os.Stat(filepath.Join(absPath, "save.db")); !os.IsNotExist(err) {
		t.Errorf("original should stay deleted, stat err = %v", err)
	}
	trash, err := svc.ListTrash(userID)
	if err != nil {
		t.Fatalf("ListTrash: %v", err)
	}
	if len(trash) != 1 || trash[0].Path != "save.db" {
		t.Errorf("trash = %+v, want the discarded copy as save.db", trash)
	}
}

// assertSingleArchivedVersion checks that exactly one file matching pattern
// exists in folderAbs/.stversions and that it holds wantContent.
func assertSingleArchivedVersion(t *testing.T, folderAbs, pattern, wantContent string) {
	t.Helper()
	matches, err := filepath.Glob(filepath.Join(folderAbs, ".stversions", pattern))
	if err != nil {
		t.Fatalf("glob: %v", err)
	}
	if len(matches) != 1 {
		t.Fatalf("archived versions matching %q = %v, want exactly one", pattern, matches)
	}
	got, err := os.ReadFile(matches[0])
	if err != nil {
		t.Fatalf("reading archived version: %v", err)
	}
	if string(got) != wantContent {
		t.Errorf("archived version content = %q, want %q", got, wantContent)
	}
}

// Regression: ListConflicts matches any filename containing the
// ".sync-conflict-" substring (permissive, fine for a listing), but a name
// that isn't in Syncthing's real suffix format must be rejected here rather
// than silently succeeding with no effect — the old code checked the same
// loose substring and then applied a stricter regex to strip the suffix,
// so a non-matching name left the rename a no-op while still reporting
// success.
func TestResolveConflictRejectsNonConflictSuffix(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	absPath := filepath.Join(userScope, "docs")
	// Contains the marker substring but not Syncthing's real
	// date-time-shortid suffix format.
	notReallyAConflict := filepath.Join(absPath, "notes.sync-conflict-final.txt")
	if err := os.WriteFile(notReallyAConflict, []byte("original"), 0o644); err != nil {
		t.Fatalf("writing file: %v", err)
	}

	err = svc.ResolveConflict(userID, folder.ID, "notes.sync-conflict-final.txt", fbsync.ConflictActionKeep)
	if err == nil {
		t.Fatal("ResolveConflict: want error for a name that doesn't match the real conflict suffix, got nil")
	}

	got, readErr := os.ReadFile(notReallyAConflict)
	if readErr != nil {
		t.Fatalf("file should be untouched, but reading it failed: %v", readErr)
	}
	if string(got) != "original" {
		t.Errorf("file content = %q, want untouched %q", got, "original")
	}
}

func TestDeleteFolderUnregistersFromSyncthing(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	if err := svc.DeleteFolder(ctx, userID, folder.ID, false); err != nil {
		t.Fatalf("DeleteFolder: %v", err)
	}

	if _, status := getSTFolder(t, engine, folder.STFolderID); status != http.StatusNotFound {
		t.Errorf("Syncthing still reports the folder after DeleteFolder: status %d", status)
	}
	if _, err := os.Stat(filepath.Join(userScope, "docs")); err != nil {
		t.Errorf("deleteFiles=false must leave the directory on disk, stat error: %v", err)
	}
}

func TestSetFolderPausedReflectsInSyncthing(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Work", "work", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	if _, err := svc.SetFolderPaused(ctx, userID, folder.ID, true); err != nil {
		t.Fatalf("SetFolderPaused(true): %v", err)
	}
	cfg, _ := getSTFolder(t, engine, folder.STFolderID)
	if !cfg.Paused {
		t.Error("Syncthing folder not paused after SetFolderPaused(true)")
	}

	if _, err := svc.SetFolderPaused(ctx, userID, folder.ID, false); err != nil {
		t.Fatalf("SetFolderPaused(false): %v", err)
	}
	cfg, _ = getSTFolder(t, engine, folder.STFolderID)
	if cfg.Paused {
		t.Error("Syncthing folder still paused after SetFolderPaused(false)")
	}
}

func TestPairDeviceRegistersDeviceAndSharesExistingFolders(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngine := newRunningEngine(t) // stands in for a real desktop app's own Syncthing
	userScope := t.TempDir()
	svc, userID := newTestService(t, serverEngine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Shared", "shared", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	// A second pre-existing folder: PairDevice shares every one of the
	// user's folders with the new device concurrently (see
	// errgroup.WithContext in PairDevice) — this exercises that with more
	// than one, so a data race or one goroutine clobbering another's result
	// would show up here rather than only in a single-folder scenario.
	folder2, err := svc.CreateFolder(ctx, userID, "Shared2", "shared2", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder (segunda pasta): %v", err)
	}

	token, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatalf("IssuePairingCode: %v", err)
	}

	realDeviceID := deviceID(t, deviceEngine)
	link, err := svc.PairDevice(ctx, token.Code, realDeviceID, "Meu Laptop", "linux")
	if err != nil {
		t.Fatalf("PairDevice: %v", err)
	}
	if link.OwnerUserID != userID {
		t.Errorf("paired DeviceLink.OwnerUserID = %d, want %d", link.OwnerUserID, userID)
	}

	// Ground truth on the server's real Syncthing config.
	cfg, status := getSTFolder(t, serverEngine, folder.STFolderID)
	if status != http.StatusOK {
		t.Fatalf("folder disappeared from Syncthing after pairing: status %d", status)
	}
	shared := false
	for _, d := range cfg.Devices {
		if d.DeviceID == realDeviceID {
			shared = true
		}
	}
	if !shared {
		t.Errorf("VULNERABLE: pre-existing folder was not shared with the newly paired device")
	}

	cfg2, status2 := getSTFolder(t, serverEngine, folder2.STFolderID)
	if status2 != http.StatusOK {
		t.Fatalf("second folder disappeared from Syncthing after pairing: status %d", status2)
	}
	shared2 := false
	for _, d := range cfg2.Devices {
		if d.DeviceID == realDeviceID {
			shared2 = true
		}
	}
	if !shared2 {
		t.Errorf("VULNERABLE: second pre-existing folder was not shared with the newly paired device")
	}

	// The pairing code is single-use.
	if _, err := svc.PairDevice(ctx, token.Code, realDeviceID, "Retry", "linux"); err == nil {
		t.Error("VULNERABLE: pairing code was accepted a second time")
	}
}

// Pairing a device (or a change in who a folder is shared with) must only
// touch the device list: it used to resume a paused folder and drop its quota
// budget, with our own record still saying "paused".
func TestSharingAFolderKeepsItPausedAndItsBudget(t *testing.T) {
	engine := newRunningEngine(t)
	svc, userID := newTestService(t, engine, t.TempDir())
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Shared", "shared", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatal(err)
	}
	if folder, err = svc.SetFolderPaused(ctx, userID, folder.ID, true); err != nil {
		t.Fatal(err)
	}
	stCall(t, engine, http.MethodPatch, "/rest/config/folders/"+folder.STFolderID, map[string]int64{"maxIncomingBytes": 1234})
	check := func(after string, devices int) {
		t.Helper()
		cfg, _ := getSTFolder(t, engine, folder.STFolderID)
		if cfg == nil || !cfg.Paused || cfg.MaxIncomingBytes != 1234 || len(cfg.Devices) != devices {
			t.Fatalf("after %s: %+v", after, cfg)
		}
	}
	token, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatal(err)
	}
	link, err := svc.PairDevice(ctx, token.Code, deviceID(t, newRunningEngine(t)), "Laptop", "linux")
	if err != nil {
		t.Fatal(err)
	}
	check("pairing", 2)
	// The device stops being anyone's allowed one: taken out by reconcile.
	if err := svc.SetFolderGuests(ctx, folder, nil, fbsync.DeviceMap{99: {link.STDeviceID}}); err != nil {
		t.Fatal(err)
	}
	check("removing a guest", 1)
}

// Regression: shareFolderWithDevice read a folder's Syncthing config,
// appended a device, and PUT the whole thing back — two PairDevice calls
// racing to share the SAME folder with two different devices (e.g. two
// devices paired for the same owner in quick succession) could lose one
// share: the second PUT overwrote the first's still-uncommitted change.
func TestPairDeviceConcurrentPairingsBothShareSameFolder(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngineA := newRunningEngine(t)
	deviceEngineB := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, serverEngine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Shared", "shared", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	tokenA, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatalf("IssuePairingCode (A): %v", err)
	}
	tokenB, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatalf("IssuePairingCode (B): %v", err)
	}

	deviceIDA := deviceID(t, deviceEngineA)
	deviceIDB := deviceID(t, deviceEngineB)

	var wg sync.WaitGroup
	errs := make(chan error, 2)
	wg.Add(2)
	go func() {
		defer wg.Done()
		if _, err := svc.PairDevice(ctx, tokenA.Code, deviceIDA, "Device A", "linux"); err != nil {
			errs <- fmt.Errorf("PairDevice A: %w", err)
		}
	}()
	go func() {
		defer wg.Done()
		if _, err := svc.PairDevice(ctx, tokenB.Code, deviceIDB, "Device B", "linux"); err != nil {
			errs <- fmt.Errorf("PairDevice B: %w", err)
		}
	}()
	wg.Wait()
	close(errs)
	for err := range errs {
		t.Fatalf("%v", err)
	}

	cfg, status := getSTFolder(t, serverEngine, folder.STFolderID)
	if status != http.StatusOK {
		t.Fatalf("folder disappeared from Syncthing after concurrent pairing: status %d", status)
	}
	sharedWith := map[string]bool{}
	for _, d := range cfg.Devices {
		sharedWith[d.DeviceID] = true
	}
	if !sharedWith[deviceIDA] {
		t.Errorf("VULNERABLE: folder not shared with device A after concurrent pairing (lost update)")
	}
	if !sharedWith[deviceIDB] {
		t.Errorf("VULNERABLE: folder not shared with device B after concurrent pairing (lost update)")
	}
}

// Regression: PairDevice used to save the DeviceLink only after sharing
// every existing folder with the new device — if a share call failed
// partway through, addDevice had already registered the device with the
// real Syncthing sidecar, but no DeviceLink existed in storage, so the
// owner had no way to see or revoke it through the API. This forces a
// realistic share failure (the folder disappears from Syncthing behind our
// back, e.g. an external hiccup) and asserts the device is still visible
// via ListDevices even though PairDevice itself returns an error.
func TestPairDeviceSavesLinkEvenWhenFolderShareFails(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, serverEngine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Shared", "shared", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	// Remove the folder from Syncthing directly (not through svc), so the
	// storage record survives but shareFolderWithDevice's GET below 404s.
	client, baseURL := serverEngine.Client()
	delReq, _ := http.NewRequest(http.MethodDelete, baseURL+"/rest/config/folders/"+folder.STFolderID, nil)
	delResp, err := client.Do(delReq)
	if err != nil {
		t.Fatalf("removing folder from Syncthing directly: %v", err)
	}
	delResp.Body.Close()

	token, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatalf("IssuePairingCode: %v", err)
	}
	realDeviceID := deviceID(t, deviceEngine)

	if _, err := svc.PairDevice(ctx, token.Code, realDeviceID, "Meu Laptop", "linux"); err == nil {
		t.Fatal("expected PairDevice to fail sharing the now-missing folder")
	}

	devices, err := svc.ListDevices(userID)
	if err != nil {
		t.Fatalf("ListDevices: %v", err)
	}
	found := false
	for _, d := range devices {
		if d.STDeviceID == realDeviceID {
			found = true
		}
	}
	if !found {
		t.Error("VULNERABLE: device link not saved after a partial pairing failure — orphaned in Syncthing, invisible to the API")
	}
}

func TestRevokeDeviceRemovesFromSyncthing(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, serverEngine, userScope)

	token, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatalf("IssuePairingCode: %v", err)
	}
	realDeviceID := deviceID(t, deviceEngine)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	link, err := svc.PairDevice(ctx, token.Code, realDeviceID, "Device", "linux")
	if err != nil {
		t.Fatalf("PairDevice: %v", err)
	}

	if err := svc.RevokeDevice(ctx, userID, link.ID); err != nil {
		t.Fatalf("RevokeDevice: %v", err)
	}

	client, baseURL := serverEngine.Client()
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/rest/config/devices/"+realDeviceID, nil)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("GET device config: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusNotFound {
		t.Errorf("VULNERABLE: Syncthing still reports the revoked device, status %d", resp.StatusCode)
	}
}

// VULNERABLE regression this guards against: before FolderStatus existed, a
// client had no way to learn a folder's CURRENT state — only future
// StateChanged events (which Syncthing only emits on a transition) — so an
// already-idle folder looked permanently "unknown" to a client that just
// opened the folder list or reconnected to the event stream.
func TestFolderStatusReturnsARealSyncthingState(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Fotos", "fotos", fbsync.ModeSendOnly, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	state, err := svc.FolderStatus(ctx, userID, folder.ID)
	if err != nil {
		t.Fatalf("FolderStatus: %v", err)
	}

	validStates := map[string]bool{
		"idle": true, "scanning": true, "syncing": true,
		"scan-waiting": true, "sync-waiting": true, "sync-preparing": true,
		"error": true,
	}
	if !validStates[state] {
		t.Errorf("FolderStatus = %q, want one of Syncthing's known folder states", state)
	}
}

// VULNERABLE regression this guards against: before FolderErrors existed, a
// client had no way to learn WHICH files in a folder were failing to sync
// and WHY — only a folder-wide "error" state with no detail (or, live, an
// aggregate message on StateChanged) — this is what ownCloud-style
// per-file error messages need on the backend side.
func TestFolderErrorsReturnsEmptyListForAHealthyFolder(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Fotos", "fotos", fbsync.ModeSendOnly, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	errs, err := svc.FolderErrors(ctx, userID, folder.ID)
	if err != nil {
		t.Fatalf("FolderErrors: %v", err)
	}
	if len(errs) != 0 {
		t.Errorf("FolderErrors = %v, want empty for a healthy folder", errs)
	}
}

func TestFolderStatusInfoReportsStateAndMissingDisk(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	info, err := svc.FolderStatusInfo(ctx, userID, folder.ID)
	if err != nil {
		t.Fatalf("FolderStatusInfo: %v", err)
	}
	if info.State == "" {
		t.Errorf("State is empty for a running, unpaused folder")
	}
	if info.DiskMissing {
		t.Errorf("DiskMissing = true with the .stfolder marker present")
	}
	if info.FileErrors != 0 {
		t.Errorf("FileErrors = %d for a healthy folder, want 0", info.FileErrors)
	}

	// An unmounted external disk looks exactly like this: the folder's
	// directory (and its marker) are gone.
	if err := os.Remove(filepath.Join(userScope, "docs", ".stfolder")); err != nil {
		t.Fatalf("removing marker: %v", err)
	}
	info, err = svc.FolderStatusInfo(ctx, userID, folder.ID)
	if err != nil {
		t.Fatalf("FolderStatusInfo after marker removal: %v", err)
	}
	if !info.DiskMissing {
		t.Errorf("DiskMissing = false after the .stfolder marker was removed")
	}
}

func TestListDeviceStatusesReportsPresence(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngine := newRunningEngine(t)
	svc, userID := newTestService(t, serverEngine, t.TempDir())

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	token, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatalf("IssuePairingCode: %v", err)
	}
	link, err := svc.PairDevice(ctx, token.Code, deviceID(t, deviceEngine), "Meu Laptop", "linux")
	if err != nil {
		t.Fatalf("PairDevice: %v", err)
	}

	statuses, err := svc.ListDeviceStatuses(ctx, userID)
	if err != nil {
		t.Fatalf("ListDeviceStatuses: %v", err)
	}
	if len(statuses) != 1 || statuses[0].ID != link.ID {
		t.Fatalf("ListDeviceStatuses = %+v, want exactly the paired device", statuses)
	}
	// The two test engines never discover each other, so the device is
	// known to Syncthing but not connected — reported as false, not unknown.
	if statuses[0].Connected == nil {
		t.Fatalf("Connected = nil, want a definite value from Syncthing")
	}
	if *statuses[0].Connected {
		t.Errorf("Connected = true for a device that never connected")
	}
}

func TestSyncActionsAreAudited(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	if _, err := svc.SetFolderPaused(ctx, userID, folder.ID, true); err != nil {
		t.Fatalf("pause: %v", err)
	}
	absPath := filepath.Join(userScope, "docs")
	if err := os.WriteFile(filepath.Join(absPath, "r.txt"), []byte("v1"), 0o644); err != nil {
		t.Fatal(err)
	}
	conflictRel := "r.sync-conflict-20260101-120000-ABCDEFG.txt"
	if err := os.WriteFile(filepath.Join(absPath, conflictRel), []byte("v2"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := svc.ResolveConflict(userID, folder.ID, conflictRel, fbsync.ConflictActionDiscard); err != nil {
		t.Fatalf("ResolveConflict: %v", err)
	}

	entries, err := svc.ListAudit(userID, false, 10)
	if err != nil {
		t.Fatalf("ListAudit: %v", err)
	}
	want := []fbsync.AuditAction{fbsync.AuditConflictDrop, fbsync.AuditFolderPause, fbsync.AuditFolderCreate}
	if len(entries) != len(want) {
		t.Fatalf("audit = %d entries, want %d", len(entries), len(want))
	}
	for i, a := range want {
		if entries[i].Action != a || entries[i].OwnerUserID != userID || entries[i].ActorUserID != userID {
			t.Errorf("entry %d = %+v, want action %s by/for user %d", i, entries[i], a, userID)
		}
	}
	if entries[0].Detail != "r.txt" {
		t.Errorf("conflict entry detail = %q, want the original file r.txt", entries[0].Detail)
	}
}

func TestDiskMonitorPausesOnMissingMarkerAndResumesOnlyItsOwnPause(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	auto, err := svc.CreateFolder(ctx, userID, "Auto", "auto", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder auto: %v", err)
	}
	manual, err := svc.CreateFolder(ctx, userID, "Manual", "manual", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder manual: %v", err)
	}
	if _, err := svc.SetFolderPaused(ctx, userID, manual.ID, true); err != nil {
		t.Fatalf("manual pause: %v", err)
	}

	// Both disks "unmount".
	for _, p := range []string{"auto", "manual"} {
		if err := os.Remove(filepath.Join(userScope, p, ".stfolder")); err != nil {
			t.Fatalf("removing marker: %v", err)
		}
	}
	svc.CheckFolderDisks(ctx)

	got, _ := svc.GetFolder(userID, auto.ID)
	if !got.Paused || got.PausedReason != fbsync.PausedReasonDiskMissing {
		t.Fatalf("auto after marker loss = paused %v reason %q, want paused by the monitor", got.Paused, got.PausedReason)
	}
	alerts, err := svc.DiskAlerts()
	if err != nil || len(alerts) != 1 || alerts[0].FolderID != auto.ID {
		t.Errorf("DiskAlerts = %+v (err %v), want only the monitor-paused folder", alerts, err)
	}

	// Disks come back.
	for _, p := range []string{"auto", "manual"} {
		if err := os.WriteFile(filepath.Join(userScope, p, ".stfolder"), nil, 0o644); err != nil {
			t.Fatalf("restoring marker: %v", err)
		}
	}
	svc.CheckFolderDisks(ctx)

	got, _ = svc.GetFolder(userID, auto.ID)
	if got.Paused || got.PausedReason != "" {
		t.Errorf("auto after marker restored = paused %v reason %q, want resumed", got.Paused, got.PausedReason)
	}
	gotManual, _ := svc.GetFolder(userID, manual.ID)
	if !gotManual.Paused {
		t.Errorf("VULNERABLE: the monitor resumed a folder the owner paused by hand")
	}

	entries, _ := svc.ListAudit(userID, false, 10)
	if len(entries) < 2 || entries[0].Action != fbsync.AuditDiskBack || entries[1].Action != fbsync.AuditDiskMissing || entries[0].ActorUserID != 0 {
		t.Errorf("audit head = %+v, want disk-back then disk-missing by the server (actor 0)", entries[:2])
	}
}

// VULNERABLE regression this guards against: a marker that vanished and
// came back between two monitor passes was never seen missing by the
// monitor, but Syncthing had already stopped the folder with "folder marker
// missing" and only re-checks on its own rescan interval (an hour) —
// nothing synced for that long with the disk already back.
func TestDiskMonitorRescansAFolderStuckInErrorAfterAQuickGap(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Rapida", "rapida", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	marker := filepath.Join(userScope, "rapida", ".stfolder")
	if err := os.Remove(marker); err != nil {
		t.Fatalf("removing marker: %v", err)
	}
	// Make Syncthing notice the gap right away (it would on its own scan).
	client, baseURL := engine.Client()
	scan := func() {
		req, _ := http.NewRequest(http.MethodPost, baseURL+"/rest/db/scan?folder="+folder.STFolderID, nil)
		if resp, err := client.Do(req); err == nil {
			resp.Body.Close()
		}
	}
	scan()
	waitState := func(want string) string {
		var state string
		for i := 0; i < 100; i++ {
			state, _ = svc.FolderStatus(ctx, userID, folder.ID)
			if state == want {
				return state
			}
			time.Sleep(100 * time.Millisecond)
		}
		return state
	}
	if got := waitState("error"); got != "error" {
		t.Fatalf("state with the marker gone = %q, want error", got)
	}

	// The disk is back before the monitor ever ran.
	if err := os.WriteFile(marker, nil, 0o644); err != nil {
		t.Fatalf("restoring marker: %v", err)
	}
	svc.CheckFolderDisks(ctx)

	if got := waitState("idle"); got != "idle" {
		t.Fatalf("VULNERABLE: state after the monitor pass = %q, want idle (folder left stuck in error)", got)
	}
	if got, _ := svc.GetFolder(userID, folder.ID); got.Paused {
		t.Error("a folder the monitor never saw missing must not be paused")
	}
}

// The server and a device each name their own copy of the same conflict:
// identical copies show once, and resolving removes the duplicate too;
// a copy with different bytes is never hidden or removed.
func TestConflictDuplicatesCollapseAndGoTogether(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	absPath := filepath.Join(userScope, "docs")
	write := func(name, content string) {
		if err := os.WriteFile(filepath.Join(absPath, name), []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write("nota.txt", "C")
	write("nota.sync-conflict-20261021-171422-RUNQLXH.txt", "B")
	write("nota.sync-conflict-20261021-171424-RUNQLXH.txt", "B")
	write("nota.sync-conflict-20261021-171500-OTHERDV.txt", "D")

	list, err := svc.ListConflicts(userID, folder.ID)
	if err != nil {
		t.Fatalf("ListConflicts: %v", err)
	}
	if len(list) != 2 {
		t.Fatalf("ListConflicts = %v, want the two different copies", list)
	}

	if err := svc.ResolveConflict(userID, folder.ID, "nota.sync-conflict-20261021-171422-RUNQLXH.txt", fbsync.ConflictActionDiscard); err != nil {
		t.Fatalf("ResolveConflict: %v", err)
	}
	for _, gone := range []string{"nota.sync-conflict-20261021-171422-RUNQLXH.txt", "nota.sync-conflict-20261021-171424-RUNQLXH.txt"} {
		if _, err := os.Stat(filepath.Join(absPath, gone)); !os.IsNotExist(err) {
			t.Errorf("%s should be gone (stat err %v)", gone, err)
		}
	}
	if _, err := os.Stat(filepath.Join(absPath, "nota.sync-conflict-20261021-171500-OTHERDV.txt")); err != nil {
		t.Errorf("the different copy must stay: %v", err)
	}
	assertSingleArchivedVersion(t, absPath, "nota~*.txt", "B")
}

// EnsureFolderSyncSettings runs at every boot over every folder of every
// user. It was sequential; now each folder is its own Syncthing config
// round trip, in a bounded errgroup. What a parallel pass must never do is
// mix one folder's settings into another's — so this exercises it with two
// folders whose settings differ, and asserts against the real Syncthing
// config afterwards. Run with -race, it also covers the shared Service
// being used from several goroutines at once.
func TestEnsureFolderSyncSettingsKeepsEachFoldersOwnSettings(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	quiet, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 2, true)
	if err != nil {
		t.Fatalf("CreateFolder docs: %v", err)
	}
	loud, err := svc.CreateFolder(ctx, userID, "Fotos", "fotos", fbsync.ModeBidirectional, 0, 7, false)
	if err != nil {
		t.Fatalf("CreateFolder fotos: %v", err)
	}

	if err := svc.EnsureFolderSyncSettings(ctx); err != nil {
		t.Fatalf("EnsureFolderSyncSettings: %v", err)
	}

	for _, want := range []struct {
		name         string
		stFolderID   string
		maxConflicts int
		ignoreDelete bool
	}{
		{"docs", quiet.STFolderID, 2, true},
		{"fotos", loud.STFolderID, 7, false},
	} {
		cfg, status := getSTFolder(t, engine, want.stFolderID)
		if status != http.StatusOK {
			t.Fatalf("%s: Syncthing does not know the folder: status %d", want.name, status)
		}
		if cfg.MaxConflicts != want.maxConflicts {
			t.Errorf("VULNERABLE: %s maxConflicts = %d, want %d — a parallel pass leaked another folder's setting",
				want.name, cfg.MaxConflicts, want.maxConflicts)
		}
		if cfg.IgnoreDelete != want.ignoreDelete {
			t.Errorf("VULNERABLE: %s ignoreDelete = %v, want %v", want.name, cfg.IgnoreDelete, want.ignoreDelete)
		}
	}
}
