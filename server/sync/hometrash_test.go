package sync_test

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// Deleting outside every synced folder used to remove for good; now it is
// kept in the Lixeira under "Meus arquivos" and can come back.
func TestTrashOutsideSyncedFoldersRoundTrip(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, _ := newArchiveTestService(t, userScope)

	writeFile(t, filepath.Join(userScope, "nota.txt"), "conteúdo")
	if err := os.MkdirAll(filepath.Join(userScope, "fotos"), 0o755); err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(userScope, "fotos", "a.jpg"), "jpg")

	// What the delete handler does: trash first, then remove.
	if err := svc.TrashBeforeDelete(userID, "/nota.txt", false); err != nil {
		t.Fatalf("TrashBeforeDelete file: %v", err)
	}
	if err := svc.TrashBeforeDelete(userID, "/fotos", true); err != nil {
		t.Fatalf("TrashBeforeDelete dir: %v", err)
	}
	_ = os.RemoveAll(filepath.Join(userScope, "fotos"))

	items, err := svc.ListTrash(userID)
	if err != nil {
		t.Fatalf("ListTrash: %v", err)
	}
	byPath := map[string]*fbsync.TrashItem{}
	for _, it := range items {
		byPath[it.Path] = it
	}
	nota, ok := byPath["nota.txt"]
	if !ok || nota.FolderID != fbsync.HomeFolderID || nota.FolderLabel != "Meus arquivos" {
		t.Fatalf("nota.txt not in the trash as a home item: %+v", items)
	}
	if _, ok := byPath["fotos/a.jpg"]; !ok {
		t.Fatalf("a file of the deleted folder is missing from the trash: %+v", items)
	}

	if err := svc.RestoreVersion(context.Background(), userID, fbsync.HomeFolderID, "nota.txt", nota.LatestTaken); err != nil {
		t.Fatalf("RestoreVersion home: %v", err)
	}
	if got := readFile(t, filepath.Join(userScope, "nota.txt")); got != "conteúdo" {
		t.Fatalf("restored content = %q", got)
	}

	if err := svc.PurgeVersions(userID, fbsync.HomeFolderID, "fotos/a.jpg"); err != nil {
		t.Fatalf("PurgeVersions home: %v", err)
	}
	if items, _ := svc.ListTrash(userID); len(items) != 0 {
		t.Fatalf("trash should be empty after restore + purge: %+v", items)
	}
}

// Deleting a folder that was synced: its own .stversions become old versions
// of the same files in the Lixeira (with their dates), not trash items named
// "nota~….txt"; the .stfolder marker isn't kept at all.
func TestTrashFolderAdoptsItsNestedVersions(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, _ := newArchiveTestService(t, userScope)

	proj := filepath.Join(userScope, "proj")
	for _, d := range []string{".stfolder", filepath.Join(".stversions", "docs"), "docs"} {
		if err := os.MkdirAll(filepath.Join(proj, d), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	writeFile(t, filepath.Join(proj, "docs", "nota.txt"), "atual")
	writeFile(t, filepath.Join(proj, ".stversions", "docs", "nota~20261020-204835.txt"), "antiga")

	if err := svc.TrashBeforeDelete(userID, "/proj", true); err != nil {
		t.Fatalf("TrashBeforeDelete: %v", err)
	}
	_ = os.RemoveAll(proj)

	items, err := svc.ListTrash(userID)
	if err != nil {
		t.Fatalf("ListTrash: %v", err)
	}
	if len(items) != 1 || items[0].Path != "proj/docs/nota.txt" || items[0].Versions != 2 {
		for _, it := range items {
			t.Logf("item %s (%d versions)", it.Path, it.Versions)
		}
		t.Fatalf("want one item proj/docs/nota.txt with 2 versions, got %d items", len(items))
	}
}

func TestTrashBeforeDeleteLeavesKeptVersionsAlone(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, _ := newArchiveTestService(t, userScope)

	stale := filepath.Join(userScope, ".stversions", "velho~20200101-000000.txt")
	if err := os.MkdirAll(filepath.Dir(stale), 0o755); err != nil {
		t.Fatal(err)
	}
	writeFile(t, stale, "v")

	// Deleting a kept version (or the whole store) is deleting for good.
	if err := svc.TrashBeforeDelete(userID, "/.stversions/velho~20200101-000000.txt", false); err != nil {
		t.Fatalf("TrashBeforeDelete inside .stversions: %v", err)
	}
	if _, err := os.Stat(stale); err != nil {
		t.Fatalf("a kept version was moved instead of left for the delete: %v", err)
	}
}

func TestRestoreHomeVersionUnknownIsNotFound(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, _ := newArchiveTestService(t, userScope)
	err := svc.RestoreVersion(context.Background(), userID, fbsync.HomeFolderID, "nada.txt", time.Now())
	if !errors.Is(err, fberrors.ErrNotExist) {
		t.Fatalf("restoring an unknown version = %v, want not found", err)
	}
}

// A kept version can be opened (to download it before restoring); anything
// not found among the versions on disk is not found, never a path guess.
func TestOpenVersionFindsOnlyKeptVersions(t *testing.T) {
	userScope := t.TempDir()
	svc, userID, _ := newArchiveTestService(t, userScope)

	writeFile(t, filepath.Join(userScope, "nota.txt"), "conteúdo antigo")
	if err := svc.TrashBeforeDelete(userID, "/nota.txt", false); err != nil {
		t.Fatalf("TrashBeforeDelete: %v", err)
	}
	items, err := svc.ListTrash(userID)
	if err != nil || len(items) != 1 {
		t.Fatalf("ListTrash = %v, %v", items, err)
	}

	f, info, err := svc.OpenVersion(userID, fbsync.HomeFolderID, "nota.txt", items[0].LatestTaken)
	if err != nil {
		t.Fatalf("OpenVersion: %v", err)
	}
	defer f.Close()
	if info.Size() != int64(len("conteúdo antigo")) {
		t.Fatalf("size = %d", info.Size())
	}

	for _, p := range []string{"outra.txt", "../nota.txt", ".stversions/nota.txt"} {
		if _, _, err := svc.OpenVersion(userID, fbsync.HomeFolderID, p, items[0].LatestTaken); !errors.Is(err, fberrors.ErrNotExist) {
			t.Fatalf("OpenVersion(%q) = %v, want not found", p, err)
		}
	}
	if _, _, err := svc.OpenVersion(userID, fbsync.HomeFolderID, "nota.txt", items[0].LatestTaken.Add(time.Hour)); !errors.Is(err, fberrors.ErrNotExist) {
		t.Fatalf("OpenVersion at another time = %v, want not found", err)
	}
}

// "Up to 50% of the quota": the Lixeira of a user with a 10 MiB quota keeps
// at most 5 MiB, dropping the oldest; without a quota the share caps nothing.
func TestQuotaPercentCapsTheLixeira(t *testing.T) {
	userScope := t.TempDir()
	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatal(err)
	}
	user := &users.User{Username: "u", Password: "pw", Scope: "."}
	if err := st.Users.Save(user); err != nil {
		t.Fatal(err)
	}
	svc := fbsync.NewService(st.Sync, st.Users, userScope, false, nil)
	svc.SetRetentionDefault(func() *retention.Policy {
		return &retention.Policy{KeepPerFile: 5, MaxQuotaPercent: 50}
	})

	trashMiB := func(n int) {
		for i := 0; i < n; i++ {
			name := fmt.Sprintf("f%d.bin", i)
			if err := os.WriteFile(filepath.Join(userScope, name), make([]byte, 1<<20), 0o644); err != nil {
				t.Fatal(err)
			}
			if err := svc.TrashBeforeDelete(user.ID, "/"+name, false); err != nil {
				t.Fatalf("TrashBeforeDelete: %v", err)
			}
		}
	}
	trashed := func() (n int, bytes int64) {
		items, err := svc.ListTrash(user.ID)
		if err != nil {
			t.Fatal(err)
		}
		for _, it := range items {
			n++
			bytes += it.LatestSize
		}
		return
	}

	// No quota: the share has nothing to apply to.
	trashMiB(8)
	if err := svc.PruneVersions(user.ID); err != nil {
		t.Fatal(err)
	}
	if n, _ := trashed(); n != 8 {
		t.Fatalf("without a quota %d of 8 kept, want all", n)
	}

	user.QuotaBytes = 10 << 20
	if err := st.Users.Update(user, "QuotaBytes"); err != nil {
		t.Fatal(err)
	}
	if err := svc.PruneVersions(user.ID); err != nil {
		t.Fatal(err)
	}
	if n, b := trashed(); b > 5<<20 || n != 5 {
		t.Fatalf("with a 10 MiB quota at 50%%: %d items, %d bytes; want 5 items, at most 5 MiB", n, b)
	}
}
