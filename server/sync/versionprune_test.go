package sync_test

import (
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

// seedVersion writes a version of relPath (inside the folder) taken age ago.
func seedVersion(t *testing.T, folderRoot, relPath string, age time.Duration, content string) {
	t.Helper()
	ext := filepath.Ext(relPath)
	base := relPath[:len(relPath)-len(ext)]
	name := base + "~" + time.Now().Add(-age).Format("20060102-150405") + ext
	p := filepath.Join(folderRoot, ".stversions", name)
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatalf("MkdirAll: %v", err)
	}
	writeFile(t, p, content)
}

func markFolder(t *testing.T, root string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Join(root, ".stfolder"), 0o755); err != nil {
		t.Fatalf("marker: %v", err)
	}
}

func TestPruneVersionsAppliesThePolicy(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	root := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "docs", 5)
	markFolder(t, root)
	svc.SetRetentionDefault(func() *retention.Policy {
		return &retention.Policy{KeepPerFile: 5, MaxAgeDays: 30, CountsTowardQuota: true}
	})

	writeFile(t, filepath.Join(root, "orcamento.txt"), "atual")
	seedVersion(t, root, "orcamento.txt", 40*24*time.Hour, "muito antiga")
	seedVersion(t, root, "orcamento.txt", 2*time.Hour, "recente")
	seedVersion(t, root, "sub/ata.txt", 50*24*time.Hour, "apagada e antiga")

	if err := svc.PruneVersions(userID); err != nil {
		t.Fatalf("PruneVersions: %v", err)
	}
	left := listVersionFiles(t, root)
	if len(left) != 1 {
		t.Fatalf("left %v, want only the recent version (both 40+ day ones go)", left)
	}
	if _, err := os.Stat(filepath.Join(root, ".stversions", "sub")); !os.IsNotExist(err) {
		t.Errorf("an emptied directory inside .stversions should be removed (err=%v)", err)
	}
}

func TestPruneVersionsNeverTouchesAPausedOrUnmarkedFolder(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	svc.SetRetentionDefault(func() *retention.Policy {
		return &retention.Policy{KeepPerFile: 1, MaxAgeDays: 1}
	})

	// No .stfolder: the disk may not be the one these versions belong to.
	unmarked := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "externo", 5)
	seedVersion(t, unmarked, "a.txt", 90*24*time.Hour, "x")

	paused := newSyncedFolder(t, syncStorage, userID, userScope, "f2", "pausada", 5)
	markFolder(t, paused)
	seedVersion(t, paused, "a.txt", 90*24*time.Hour, "x")
	folder, err := syncStorage.ForUser(userID).GetFolder("f2")
	if err != nil {
		t.Fatalf("GetFolder: %v", err)
	}
	folder.Paused = true
	if err := syncStorage.ForUser(userID).SaveFolder(folder); err != nil {
		t.Fatalf("SaveFolder: %v", err)
	}

	if err := svc.PruneVersions(userID); err != nil {
		t.Fatalf("PruneVersions: %v", err)
	}
	if len(listVersionFiles(t, unmarked)) != 1 || len(listVersionFiles(t, paused)) != 1 {
		t.Fatal("versions were removed from a folder without its marker or a paused one")
	}
}

func TestTrashListsPurgesAndEmpties(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, syncStorage := newArchiveTestService(t, userScope)
	root := newSyncedFolder(t, syncStorage, userID, userScope, "f1", "docs", 5)
	markFolder(t, root)

	writeFile(t, filepath.Join(root, "existe.txt"), "atual")
	seedVersion(t, root, "existe.txt", time.Hour, "v1")
	seedVersion(t, root, "apagado.txt", 3*time.Hour, "v1")
	seedVersion(t, root, "apagado.txt", 2*time.Hour, "v2")
	seedVersion(t, root, "pasta/outro.txt", time.Hour, "v1")

	items, err := svc.ListTrash(userID)
	if err != nil {
		t.Fatalf("ListTrash: %v", err)
	}
	if len(items) != 2 {
		t.Fatalf("trash = %+v, want apagado.txt and pasta/outro.txt (existe.txt still exists)", items)
	}
	var apagado *fbsync.TrashItem
	for _, it := range items {
		if it.Path == "apagado.txt" {
			apagado = it
		}
	}
	if apagado == nil || apagado.Versions != 2 || apagado.FolderID != "f1" {
		t.Fatalf("apagado.txt entry wrong: %+v", apagado)
	}

	usage, err := svc.Usage(userID)
	if err != nil {
		t.Fatalf("Usage: %v", err)
	}
	if usage.Versions != 4 || usage.DeletedFiles != 2 || usage.Bytes != 8 || usage.DeletedBytes != 6 {
		t.Fatalf("usage = %+v, want 4 versions, 2 deleted files, 8 bytes, 6 of them deleted", usage)
	}

	if err := svc.PurgeVersions(userID, "f1", "apagado.txt"); err != nil {
		t.Fatalf("PurgeVersions: %v", err)
	}
	if err := svc.PurgeVersions(userID, "f1", "../../etc/passwd"); err == nil {
		t.Fatal("PurgeVersions accepted a path that is not a kept version")
	}

	n, err := svc.EmptyTrash(userID)
	if err != nil || n != 1 {
		t.Fatalf("EmptyTrash = %d, %v; want 1 (pasta/outro.txt)", n, err)
	}
	left := listVersionFiles(t, root)
	if len(left) != 1 {
		t.Fatalf("left %v, want only the version of existe.txt", left)
	}
}
