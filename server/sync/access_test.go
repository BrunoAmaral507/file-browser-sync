package sync_test

import (
	"context"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// Symlinks sync, so a user can make one on the server that points anywhere:
// syncing it handed over the server's database.
func TestCreateFolderRefusesASymlinkOutOfTheScope(t *testing.T) {
	scope, outside := t.TempDir(), t.TempDir()
	svc, userID := newTestService(t, nil, scope)
	if err := os.Symlink(outside, filepath.Join(scope, "atalho")); err != nil {
		t.Skip("no symlinks here")
	}
	for _, p := range []string{"/atalho", "/atalho/nova"} {
		_, err := svc.CreateFolder(context.Background(), userID, "x", p, fbsync.ModeBidirectional, 0, 0, false)
		if !errors.Is(err, fbsync.ErrPathEscapesScope) {
			t.Errorf("%s: want ErrPathEscapesScope, got %v", p, err)
		}
	}
	if left, _ := os.ReadDir(outside); len(left) != 0 {
		t.Errorf("something was created out there: %v", left)
	}
}

func TestDeletedUsersStopSyncingAndDeletedFoldersGoToTrash(t *testing.T) {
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
	fica := &users.User{Username: "fica", Password: "pw", Scope: "/fica"}
	sai := &users.User{Username: "sai", Password: "pw", Scope: "/sai"}
	for _, u := range []*users.User{fica, sai} {
		if err := st.Users.Save(u); err != nil {
			t.Fatal(err)
		}
	}
	svc := fbsync.NewService(st.Sync, st.Users, root, false, engine)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	folders := map[uint]*fbsync.SyncFolder{}
	for _, u := range []*users.User{fica, sai} {
		f, err := svc.CreateFolder(ctx, u.ID, "x", "/Fotos", fbsync.ModeBidirectional, 0, 0, false)
		if err != nil {
			t.Fatal(err)
		}
		folders[u.ID] = f
		writeFile(t, filepath.Join(root, u.Scope, "Fotos", "x.txt"), "x")
	}
	if err := st.Users.Delete(sai.ID); err != nil {
		t.Fatal(err)
	}
	if err := svc.ForgetDeletedUsers(ctx); err != nil {
		t.Fatal(err)
	}
	if _, code := getSTFolder(t, engine, folders[sai.ID].STFolderID); code != http.StatusNotFound {
		t.Errorf("a deleted user's folder still syncs: %d", code)
	}
	if _, code := getSTFolder(t, engine, folders[fica.ID].STFolderID); code != http.StatusOK {
		t.Errorf("someone else's folder went with it: %d", code)
	}
	if !exists(filepath.Join(root, "sai", "Fotos", "x.txt")) {
		t.Error("the deleted user's files must stay")
	}

	if err := svc.DeleteFolder(ctx, fica.ID, folders[fica.ID].ID, true); err != nil {
		t.Fatal(err)
	}
	trash, err := svc.ListTrash(fica.ID)
	if err != nil || len(trash) != 1 || exists(filepath.Join(root, "fica", "Fotos")) {
		t.Errorf("the folder's files must be in the Lixeira, got %v (%v)", trash, err)
	}
}
