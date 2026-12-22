package sync_test

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"testing"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// newArchiveTestService is a lighter newTestService (see service_test.go):
// ArchiveBeforeWrite and ResolveSyncedPath never touch the Syncthing sidecar
// (s.st), so these tests build folder records directly in storage instead of
// going through CreateFolder — no engine, no binary, no skip.
func newArchiveTestService(t *testing.T, userScope string) (*fbsync.Service, uint, *fbsync.Storage) {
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

	archiveTestUsers = st.Users
	svc := fbsync.NewService(st.Sync, st.Users, userScope, false, nil)
	return svc, user.ID, st.Sync
}

// archiveTestUsers is the last newArchiveTestService's user store.
var archiveTestUsers users.Store

func newSyncedFolder(t *testing.T, syncStorage *fbsync.Storage, userID uint, userScope, id, pathRelative string, versionsToKeep int) string {
	t.Helper()
	absPath := filepath.Join(userScope, pathRelative)
	if err := os.MkdirAll(absPath, 0o755); err != nil {
		t.Fatalf("MkdirAll: %v", err)
	}
	folder := &fbsync.SyncFolder{
		ID:             id,
		OwnerUserID:    userID,
		STFolderID:     id + "-st",
		Label:          id,
		PathRelative:   pathRelative,
		Mode:           fbsync.ModeBidirectional,
		VersionsToKeep: versionsToKeep,
	}
	if err := syncStorage.ForUser(userID).SaveFolder(folder); err != nil {
		t.Fatalf("SaveFolder: %v", err)
	}
	return absPath
}

func writeFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatalf("WriteFile %s: %v", path, err)
	}
}

func readFile(t *testing.T, path string) string {
	t.Helper()
	b, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("ReadFile %s: %v", path, err)
	}
	return string(b)
}

// listVersionFiles returns the base names of every regular file under
// absFolderRoot/.stversions, ignoring directory structure.
func listVersionFiles(t *testing.T, absFolderRoot string) []string {
	t.Helper()
	versionsRoot := filepath.Join(absFolderRoot, ".stversions")
	var names []string
	_ = filepath.WalkDir(versionsRoot, func(p string, d os.DirEntry, err error) error {
		if err != nil {
			if os.IsNotExist(err) {
				return nil
			}
			return err
		}
		if !d.IsDir() {
			names = append(names, d.Name())
		}
		return nil
	})
	return names
}

func TestArchiveBeforeWriteMovesFileIntoStversions(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	absFolderRoot := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "fotos", 5)

	filePath := filepath.Join(absFolderRoot, "ferias.txt")
	writeFile(t, filePath, "conteudo original")

	// VULNERABLE regression this guards against: without this call, a web
	// delete/overwrite of a synced file leaves no trace at all — see
	// resourceDeleteHandler/resourcePostHandler/resourcePutHandler.
	if err := svc.ArchiveBeforeWrite(userID, "fotos/ferias.txt", false); err != nil {
		t.Fatalf("ArchiveBeforeWrite: %v", err)
	}

	// A single-file archive already relocates the original via rename — the
	// caller's own subsequent RemoveAll/OpenFile-O_TRUNC then act on an
	// already-vacated path, which is exactly why resourceDeleteHandler's
	// RemoveAll never errors afterward (RemoveAll on a missing path is a
	// no-op) and resourcePostHandler's O_TRUNC create simply starts fresh.
	if _, err := os.Stat(filePath); !os.IsNotExist(err) {
		t.Fatalf("original file should have been moved away by archiving, stat err = %v", err)
	}

	versions := listVersionFiles(t, absFolderRoot)
	if len(versions) != 1 {
		t.Fatalf("expected exactly 1 archived version, got %v", versions)
	}
	got := readFile(t, filepath.Join(absFolderRoot, ".stversions", versions[0]))
	if got != "conteudo original" {
		t.Errorf("archived content = %q, want %q", got, "conteudo original")
	}
	if filepath.Ext(versions[0]) != ".txt" {
		t.Errorf("archived name %q lost its original extension", versions[0])
	}
}

func TestArchiveBeforeWriteNoopOutsideSyncFolder(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	newSyncedFolder(t, syncStorage, userID, userScope, "f1", "fotos", 5)

	outsidePath := filepath.Join(userScope, "documentos", "nota.txt")
	if err := os.MkdirAll(filepath.Dir(outsidePath), 0o755); err != nil {
		t.Fatalf("MkdirAll: %v", err)
	}
	writeFile(t, outsidePath, "nao sincronizado")

	if err := svc.ArchiveBeforeWrite(userID, "documentos/nota.txt", false); err != nil {
		t.Fatalf("ArchiveBeforeWrite: %v", err)
	}

	if _, err := os.Stat(filepath.Join(userScope, "documentos", ".stversions")); !os.IsNotExist(err) {
		t.Errorf("a path outside every SyncFolder must never grow a .stversions directory")
	}
}

// Pausing stops the sync, not the web: a delete there still goes to the
// Lixeira, and comes back from it without Syncthing.
func TestDeleteInPausedFolderGoesToTrashAndBack(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	root := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "fotos", 5)
	writeFile(t, filepath.Join(root, ".stfolder"), "")
	folder, err := syncStorage.ForUser(userID).GetFolder("f1")
	if err != nil {
		t.Fatalf("GetFolder: %v", err)
	}
	folder.Paused = true
	if err := syncStorage.ForUser(userID).SaveFolder(folder); err != nil {
		t.Fatalf("SaveFolder: %v", err)
	}
	filePath := filepath.Join(root, "ferias.txt")
	writeFile(t, filePath, "conteudo original")

	if err := svc.TrashBeforeDelete(userID, "fotos/ferias.txt", false); err != nil {
		t.Fatalf("TrashBeforeDelete: %v", err)
	}
	items, err := svc.ListTrash(userID)
	if err != nil || len(items) != 1 {
		t.Fatalf("the deleted file must be in the Lixeira: %v %v", items, err)
	}
	if err := svc.RestoreVersion(context.Background(), userID, "f1", "ferias.txt", items[0].LatestTaken); err != nil {
		t.Fatalf("RestoreVersion: %v", err)
	}
	if got := readFile(t, filePath); got != "conteudo original" {
		t.Errorf("restored %q", got)
	}
}

// Deleting README must not count (or drop) README.md's versions, nor may
// "nota~final.txt" push out what was just kept of "nota.txt".
func TestKeepLimitOnlyCountsTheSameFile(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	root := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "fotos", 5)
	vdir := filepath.Join(root, ".stversions")
	if err := os.MkdirAll(vdir, 0o755); err != nil {
		t.Fatal(err)
	}
	for i := 1; i <= 5; i++ {
		writeFile(t, filepath.Join(vdir, fmt.Sprintf("README~2026010%d-000000.md", i)), "md")
		writeFile(t, filepath.Join(vdir, fmt.Sprintf("nota~final~2026010%d-000000.txt", i)), "final")
	}
	for _, name := range []string{"README", "nota.txt"} {
		writeFile(t, filepath.Join(root, name), "x")
		if err := svc.ArchiveBeforeWrite(userID, "fotos/"+name, false); err != nil {
			t.Fatal(err)
		}
	}
	if got := listVersionFiles(t, root); len(got) != 12 {
		t.Errorf("want the 10 old versions and the 2 new ones, got %v", got)
	}
}

// An admin replacing a file inside someone's synced folder reaches that
// person's devices, so it must keep a version there like their own write.
func TestArchiveInAnotherAccountsSyncedFolder(t *testing.T) {
	root := t.TempDir()
	svc, adminID, syncStorage := newArchiveTestService(t, root)
	ana := &users.User{Username: "ana", Password: "pw", Scope: "/ana"}
	if err := archiveTestUsers.Save(ana); err != nil {
		t.Fatal(err)
	}
	folderRoot := newSyncedFolder(t, syncStorage, ana.ID, filepath.Join(root, "ana"), "f1", "docs", 5)
	writeFile(t, filepath.Join(folderRoot, "a.txt"), "de ana")
	if err := svc.ArchiveBeforeWrite(adminID, "/ana/docs/a.txt", false); err != nil {
		t.Fatal(err)
	}
	if got := listVersionFiles(t, folderRoot); len(got) != 1 {
		t.Errorf("no version kept in the owner's folder: %v", got)
	}
}

func TestArchiveBeforeWriteRefusesSymlink(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	absFolderRoot := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "fotos", 5)

	target := filepath.Join(absFolderRoot, "real.txt")
	writeFile(t, target, "real")
	linkPath := filepath.Join(absFolderRoot, "link.txt")
	if err := os.Symlink(target, linkPath); err != nil {
		t.Skipf("symlinks not supported here: %v", err)
	}

	err := svc.ArchiveBeforeWrite(userID, "fotos/link.txt", false)
	if !errors.Is(err, fbsync.ErrArchiveFailed) {
		t.Fatalf("ArchiveBeforeWrite on a symlink = %v, want an error wrapping ErrArchiveFailed", err)
	}
	if _, err := os.Lstat(linkPath); err != nil {
		t.Errorf("the symlink itself must be left untouched after a refused archive: %v", err)
	}
}

func TestArchiveBeforeWritePrunesOldVersions(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	absFolderRoot := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "fotos", 2)
	// How many versions survive comes from the retention policy now, not
	// the folder record.
	svc.SetRetentionDefault(func() *retention.Policy {
		return &retention.Policy{KeepPerFile: 2, CountsTowardQuota: true}
	})

	versionsDir := filepath.Join(absFolderRoot, ".stversions")
	if err := os.MkdirAll(versionsDir, 0o755); err != nil {
		t.Fatalf("MkdirAll: %v", err)
	}
	// Pre-seed 3 older versions, oldest to newest, following Syncthing's own
	// naming convention (see versionTimeFormat) — more than VersionsToKeep=2
	// already, before the new archive this test triggers even happens.
	older := []string{
		"ferias~20200101-000000.txt",
		"ferias~20200102-000000.txt",
		"ferias~20200103-000000.txt",
	}
	for _, name := range older {
		writeFile(t, filepath.Join(versionsDir, name), "old:"+name)
	}

	writeFile(t, filepath.Join(absFolderRoot, "ferias.txt"), "current")
	if err := svc.ArchiveBeforeWrite(userID, "fotos/ferias.txt", false); err != nil {
		t.Fatalf("ArchiveBeforeWrite: %v", err)
	}

	versions := listVersionFiles(t, absFolderRoot)
	if len(versions) != 2 {
		t.Fatalf("VersionsToKeep=2: expected exactly 2 versions to survive pruning, got %v", versions)
	}
	// time.Now() at test time is always later than the seeded 2020 dates, so
	// the newest seeded version plus the just-created one must be the
	// survivors — the two oldest seeded ones must be gone.
	for _, stale := range older[:2] {
		for _, v := range versions {
			if v == stale {
				t.Errorf("stale version %q should have been pruned, survivors: %v", stale, versions)
			}
		}
	}
}

func TestArchiveBeforeWriteDirectoryVersionsEachFileAndCleansEmptyDirs(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	absFolderRoot := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "fotos", 5)

	treeRoot := filepath.Join(absFolderRoot, "album")
	if err := os.MkdirAll(filepath.Join(treeRoot, "sub"), 0o755); err != nil {
		t.Fatalf("MkdirAll: %v", err)
	}
	writeFile(t, filepath.Join(treeRoot, "capa.jpg"), "capa")
	writeFile(t, filepath.Join(treeRoot, "sub", "foto1.jpg"), "foto1")

	if err := svc.ArchiveBeforeWrite(userID, "fotos/album", true); err != nil {
		t.Fatalf("ArchiveBeforeWrite: %v", err)
	}
	// The caller (an HTTP delete handler in production) does the actual
	// RemoveAll of what archiveTree left behind — simulate that here too.
	if err := os.RemoveAll(treeRoot); err != nil {
		t.Fatalf("simulating the real recursive delete: %v", err)
	}

	versions := listVersionFiles(t, absFolderRoot)
	if len(versions) != 2 {
		t.Fatalf("expected both files in the tree to be archived individually, got %v", versions)
	}

	subVersionDir := filepath.Join(absFolderRoot, ".stversions", "album", "sub")
	if _, err := os.Stat(subVersionDir); err != nil {
		t.Errorf("archiveTree must preserve the tree's subdirectory structure under .stversions: %v", err)
	}
}

func TestResolveSyncedPathLongestPrefixWins(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	newSyncedFolder(t, syncStorage, userID, userScope, "outer", "fotos", 5)
	newSyncedFolder(t, syncStorage, userID, userScope, "inner", "fotos/2024", 5)

	folder, rel, err := svc.ResolveSyncedPath(userID, "fotos/2024/img.jpg")
	if err != nil {
		t.Fatalf("ResolveSyncedPath: %v", err)
	}
	if folder == nil || folder.ID != "inner" {
		t.Fatalf("nested folder: got %+v, want the innermost (longest-prefix) folder", folder)
	}
	if rel != "img.jpg" {
		t.Errorf("relative path = %q, want %q", rel, "img.jpg")
	}

	folder, rel, err = svc.ResolveSyncedPath(userID, "fotos/other.jpg")
	if err != nil {
		t.Fatalf("ResolveSyncedPath: %v", err)
	}
	if folder == nil || folder.ID != "outer" {
		t.Fatalf("outer-only path: got %+v, want the outer folder", folder)
	}
	if rel != "other.jpg" {
		t.Errorf("relative path = %q, want %q", rel, "other.jpg")
	}

	folder, _, err = svc.ResolveSyncedPath(userID, "documentos/nota.txt")
	if err != nil {
		t.Fatalf("ResolveSyncedPath: %v", err)
	}
	if folder != nil {
		t.Errorf("path outside every folder: got %+v, want nil", folder)
	}
}
