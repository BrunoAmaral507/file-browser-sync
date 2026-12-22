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

	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/groups"
	"github.com/brunoamaral507/file-browser-sync/server/sharing"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// "A creates the group Amigos with B and shares a folder, Can edit": B's
// computer syncs A's folder both ways, and leaving the group takes B's
// device off it. Three real Syncthings: the server's, A's and B's.
func TestSharedFolderSyncsWithTheGuestsDevice(t *testing.T) {
	server := newRunningEngine(t)
	devA := newRunningEngine(t)
	devB := newRunningEngine(t)
	serverAddr := isolate(t, server)
	addrA := isolate(t, devA)
	addrB := isolate(t, devB)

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
	a := &users.User{Username: "a", Password: "pw", Scope: "/a",
		Perm: users.Permissions{Create: true, Modify: true, Delete: true, Share: true, Download: true}}
	b := &users.User{Username: "b", Password: "pw", Scope: "/b"}
	for _, u := range []*users.User{a, b} {
		if err := st.Users.Save(u); err != nil {
			t.Fatal(err)
		}
		_ = os.MkdirAll(filepath.Join(root, u.Scope), 0o755)
	}
	svc := fbsync.NewService(st.Sync, st.Users, root, false, server)
	mgr := sharing.New(st, svc)

	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()

	serverDir := filepath.Join(root, "a", "Projetos")
	_ = os.MkdirAll(serverDir, 0o755)
	writeFile(t, filepath.Join(serverDir, "x.txt"), "do A")

	amigos := &groups.Group{OwnerUserID: a.ID, Name: "Amigos", Members: []uint{b.ID}}
	if err := st.Groups.Save(amigos); err != nil {
		t.Fatal(err)
	}
	g := &grants.Grant{OwnerUserID: a.ID, Path: "/Projetos", IsDir: true, GranteeGroupID: amigos.ID, Mode: grants.ModeWrite}
	if err := st.Grants.Save(g); err != nil {
		t.Fatal(err)
	}

	srvID := deviceID(t, server)
	pair := func(u *users.User, e *syncthingmgr.Engine, addr string) string {
		id := deviceID(t, e)
		token, err := svc.IssuePairingCode(u.ID)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := svc.PairDevice(ctx, token.Code, id, u.Username, "linux"); err != nil {
			t.Fatalf("PairDevice: %v", err)
		}
		stCall(t, server, http.MethodPatch, "/rest/config/devices/"+id, map[string]any{"addresses": []string{addr}})
		stCall(t, e, http.MethodPost, "/rest/config/devices", map[string]any{
			"deviceID": srvID, "name": "servidor", "addresses": []string{serverAddr},
		})
		return id
	}
	idA := pair(a, devA, addrA)
	idB := pair(b, devB, addrB)

	// B: "Sincronizar" on the folder A shared — it becomes A's synced
	// folder, shared with both computers.
	access, err := mgr.StartSync(ctx, b.ID, g.ID, "")
	if err != nil {
		t.Fatalf("StartSync: %v", err)
	}
	if access.Folder.OwnerUserID != a.ID || access.Mode != grants.ModeWrite {
		t.Fatalf("the folder stays A's, B may edit: %+v", access)
	}
	// A folder inside one that already syncs cannot sync on its own.
	if _, err := mgr.StartSync(ctx, b.ID, g.ID, "/sub"); !errors.Is(err, sharing.ErrNested) {
		t.Fatalf("subfolder of a synced folder: want ErrNested, got %v", err)
	}
	cfg, _ := getSTFolder(t, server, access.Folder.STFolderID)
	has := map[string]bool{}
	for _, d := range cfg.Devices {
		has[d.DeviceID] = true
	}
	if !has[idA] || !has[idB] {
		t.Fatalf("the server folder must reach A's and B's devices: %+v", cfg.Devices)
	}

	link := func(e *syncthingmgr.Engine) string {
		dir := t.TempDir()
		_ = os.MkdirAll(filepath.Join(dir, ".stfolder"), 0o755)
		stCall(t, e, http.MethodPost, "/rest/config/folders", map[string]any{
			"id": access.Folder.STFolderID, "label": "Projetos", "path": dir, "type": "sendreceive",
			"devices":         []map[string]string{{"deviceID": srvID}},
			"rescanIntervalS": 2, "fsWatcherEnabled": false,
		})
		return dir
	}
	dirA, dirB := link(devA), link(devB)
	waitFor(t, "B's computer to receive A's file", time.Minute, func() bool {
		return exists(filepath.Join(dirB, "x.txt"))
	})

	// B edits: it lands in A's folder on the server and on A's computer.
	writeFile(t, filepath.Join(dirB, "do-b.txt"), "do B")
	waitFor(t, "B's file on the server and on A's computer", time.Minute, func() bool {
		return exists(filepath.Join(serverDir, "do-b.txt")) && exists(filepath.Join(dirA, "do-b.txt"))
	})
	if exists(filepath.Join(root, "b", "do-b.txt")) || exists(filepath.Join(root, "b", "Projetos")) {
		t.Fatal("nothing must land in B's own folder")
	}

	// A renames the folder: B's computer stays on it, with nothing to do.
	svc.SetShareMover(st.Grants.MoveSynced)
	oldDir := serverDir
	serverDir = filepath.Join(root, "a", "Obras")
	if moved, err := svc.MoveSynced(ctx, a.ID, "/Projetos", "/Obras", func() error { return os.Rename(oldDir, serverDir) }); !moved || err != nil {
		t.Fatalf("MoveSynced: %v %v", moved, err)
	}
	if err := mgr.Reconcile(ctx); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	cfg, _ = getSTFolder(t, server, access.Folder.STFolderID)
	has = map[string]bool{}
	for _, d := range cfg.Devices {
		has[d.DeviceID] = true
	}
	if !has[idA] || !has[idB] || cfg.Path != serverDir {
		t.Fatalf("after the rename: %+v", cfg)
	}
	if list, _ := mgr.SharedFolders(b.ID); len(list) != 1 || list[0].Grant.Name() != "Obras" {
		t.Fatalf("B's shared folders after the rename: %+v", list)
	}
	writeFile(t, filepath.Join(dirB, "do-b2.txt"), "do B")
	waitFor(t, "B's file after the rename", time.Minute, func() bool {
		return exists(filepath.Join(serverDir, "do-b2.txt")) && exists(filepath.Join(dirA, "do-b2.txt"))
	})
	if g, err = st.Grants.Get(g.ID); err != nil {
		t.Fatal(err)
	}

	// "Pode ver": B's client here is a plain Syncthing in "sendreceive", which
	// knows nothing of our permissions — the server is what must refuse.
	g.Mode = grants.ModeRead
	if err := st.Grants.Save(g); err != nil {
		t.Fatal(err)
	}
	if err := mgr.Reconcile(ctx); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	writeFile(t, filepath.Join(dirB, "x.txt"), "alterado por B")
	writeFile(t, filepath.Join(dirB, "intruso.txt"), "de B")
	if err := os.Remove(filepath.Join(dirB, "do-b.txt")); err != nil {
		t.Fatal(err)
	}
	time.Sleep(8 * time.Second)
	writeFile(t, filepath.Join(dirA, "novo-de-a.txt"), "do A")
	waitFor(t, "A's new file to still reach B", time.Minute, func() bool {
		return exists(filepath.Join(dirB, "novo-de-a.txt"))
	})
	for _, dir := range []string{serverDir, dirA} {
		if got, _ := os.ReadFile(filepath.Join(dir, "x.txt")); string(got) != "do A" {
			t.Errorf("a viewer changed the owner's file in %s: %q", dir, got)
		}
		if !exists(filepath.Join(dir, "do-b.txt")) || exists(filepath.Join(dir, "intruso.txt")) {
			t.Errorf("a viewer deleted or added files in %s", dir)
		}
	}

	// B leaves the group: B's device is taken off the folder.
	amigos.Members = nil
	if err := st.Groups.Save(amigos); err != nil {
		t.Fatal(err)
	}
	if err := mgr.Reconcile(ctx); err != nil {
		t.Fatalf("Reconcile: %v", err)
	}
	cfg, _ = getSTFolder(t, server, access.Folder.STFolderID)
	for _, d := range cfg.Devices {
		if d.DeviceID == idB {
			t.Fatal("B's device must be off the folder after leaving the group")
		}
	}
	stillA := false
	for _, d := range cfg.Devices {
		stillA = stillA || d.DeviceID == idA
	}
	if !stillA {
		t.Fatal("A's own device must stay")
	}
	writeFile(t, filepath.Join(dirB, "depois.txt"), "não pode chegar")
	time.Sleep(8 * time.Second)
	if exists(filepath.Join(serverDir, "depois.txt")) {
		t.Fatal("after leaving, B's changes must not reach A's folder")
	}
	if list, _ := mgr.SharedFolders(b.ID); len(list) != 0 {
		t.Fatalf("nothing shared with B anymore, got %d", len(list))
	}
}
