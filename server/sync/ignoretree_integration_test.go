package sync_test

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// VULNERABLE regression this guards against: before Service.FolderTree
// existed, a client had no way to see what a folder actually contains on
// disk alongside which of it its own ignore patterns are currently
// skipping — GET /rest/db/browse (Syncthing's own tree endpoint) actively
// HIDES already-ignored entries instead of showing them, the opposite of
// what this read-only view needs.
func TestFolderTreeReflectsRealFilesAndIgnorePatterns(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userID, "Fotos", "fotos", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	absPath := filepath.Join(userScope, "fotos")

	if err := os.WriteFile(filepath.Join(absPath, "photo.jpg"), []byte("x"), 0o644); err != nil {
		t.Fatalf("writing photo.jpg: %v", err)
	}
	if err := os.MkdirAll(filepath.Join(absPath, "node_modules"), 0o755); err != nil {
		t.Fatalf("MkdirAll node_modules: %v", err)
	}
	if err := os.WriteFile(filepath.Join(absPath, "node_modules", "left-pad.js"), []byte("x"), 0o644); err != nil {
		t.Fatalf("writing node_modules/left-pad.js: %v", err)
	}

	if err := svc.SetIgnorePatterns(ctx, userID, folder.ID, []string{"node_modules"}); err != nil {
		t.Fatalf("SetIgnorePatterns: %v", err)
	}

	tree, err := svc.FolderTree(ctx, userID, folder.ID)
	if err != nil {
		t.Fatalf("FolderTree: %v", err)
	}

	byName := map[string]*fbsync.FolderTree{}
	for _, e := range tree.Entries {
		byName[e.Name] = e
	}

	photo, ok := byName["photo.jpg"]
	if !ok {
		t.Fatal("photo.jpg missing from the tree")
	}
	if photo.Ignored {
		t.Error("photo.jpg should not be ignored")
	}

	nodeModules, ok := byName["node_modules"]
	if !ok {
		t.Fatal("node_modules missing from the tree")
	}
	if !nodeModules.Ignored {
		t.Error("node_modules should be ignored")
	}
	if len(nodeModules.Entries) != 1 || !nodeModules.Entries[0].Ignored {
		t.Error("node_modules/left-pad.js should be ignored too (propagated from its parent)")
	}
}

// A second user's own folder must never leak into the first user's tree —
// same isolation invariant every other sync/ endpoint enforces via
// GetFolder's ownership check. Both users share the SAME Service/storage
// here (unlike the other tests in this file), since that's what actually
// exercises the ownership check rather than just two unrelated storage
// buckets that would never contain the folder anyway.
func TestFolderTreeRejectsAnotherUsersFolder(t *testing.T) {
	engine := newRunningEngine(t)

	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatalf("storm.Open: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatalf("bolt.NewStorage: %v", err)
	}

	userA := &users.User{Username: "userA", Password: "pw", Scope: "."}
	if err := st.Users.Save(userA); err != nil {
		t.Fatalf("saving userA: %v", err)
	}
	userB := &users.User{Username: "userB", Password: "pw", Scope: "."}
	if err := st.Users.Save(userB); err != nil {
		t.Fatalf("saving userB: %v", err)
	}

	svc := fbsync.NewService(st.Sync, st.Users, t.TempDir(), false, engine)

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	folder, err := svc.CreateFolder(ctx, userA.ID, "Fotos", "fotos", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	if _, err := svc.FolderTree(ctx, userB.ID, folder.ID); err == nil {
		t.Error("VULNERABLE: userB was able to read userA's folder tree")
	}
}
