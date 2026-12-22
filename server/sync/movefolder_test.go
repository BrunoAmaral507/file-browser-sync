package sync_test

import (
	"context"
	"errors"
	"net/http"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

type moveEnv struct {
	*testing.T
	root   string
	engine *syncthingmgr.Engine
	st     *storage.Storage
	svc    *fbsync.Service
	user   uint
	ctx    context.Context
}

func newMoveEnv(t *testing.T) *moveEnv {
	t.Helper()
	engine := newRunningEngine(t)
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
	root := t.TempDir()
	svc := fbsync.NewService(st.Sync, st.Users, root, false, engine)
	svc.SetShareMover(st.Grants.MoveSynced)
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Minute)
	t.Cleanup(cancel)
	return &moveEnv{t, root, engine, st, svc, user.ID, ctx}
}

func (e *moveEnv) abs(p string) string { return filepath.Join(e.root, filepath.FromSlash(p)) }

func (e *moveEnv) move(from, to string) {
	e.Helper()
	moved, err := e.svc.MoveSynced(e.ctx, e.user, from, to, func() error { return os.Rename(e.abs(from), e.abs(to)) })
	if !moved || err != nil {
		e.Fatalf("MoveSynced %s → %s: %v %v", from, to, moved, err)
	}
}

// at checks where the record and Syncthing have the folder.
func (e *moveEnv) at(id, want string, paused bool, former ...string) {
	e.Helper()
	f, err := e.svc.GetFolder(e.user, id)
	if err != nil {
		e.Fatal(err)
	}
	if f.PathRelative != want || f.MovingFrom+f.MovingTo != "" || f.Paused != paused || !slices.Equal(f.FormerPaths, former) {
		e.Errorf("record: %+v, want %s (paused %v, before at %v)", f, want, paused, former)
	}
	cfg, _ := getSTFolder(e.T, e.engine, f.STFolderID)
	if cfg == nil || cfg.Path != e.abs(want) || cfg.Paused != paused {
		e.Errorf("syncthing: %+v, want %s (paused %v)", cfg, want, paused)
	}
}

// The devices of a folder renamed on the server have nothing to do: same
// files, same times, and what either side changes next still arrives. Two
// real Syncthings.
func TestMovedFolderKeepsSyncing(t *testing.T) {
	e := newMoveEnv(t)
	device := newRunningEngine(t)
	serverAddr, deviceAddr := isolate(t, e.engine), isolate(t, device)

	old := time.Now().Add(-48 * time.Hour).Truncate(time.Second)
	if err := os.MkdirAll(e.abs("Casa/Fotos/sub"), 0o755); err != nil {
		t.Fatal(err)
	}
	for _, n := range []string{"a.txt", "sub/b.txt"} {
		p := e.abs("Casa/Fotos/" + n)
		writeFile(t, p, "conteúdo de "+n)
		if err := os.Chtimes(p, old, old); err != nil {
			t.Fatal(err)
		}
	}
	folder, err := e.svc.CreateFolder(e.ctx, e.user, "Fotos", "/Casa/Fotos", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatal(err)
	}
	devID, srvID := deviceID(t, device), deviceID(t, e.engine)
	token, err := e.svc.IssuePairingCode(e.user)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.svc.PairDevice(e.ctx, token.Code, devID, "Computador", "linux"); err != nil {
		t.Fatal(err)
	}
	stCall(t, e.engine, http.MethodPatch, "/rest/config/devices/"+devID, map[string]any{"addresses": []string{deviceAddr}})
	dir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dir, ".stfolder"), 0o755); err != nil {
		t.Fatal(err)
	}
	stCall(t, device, http.MethodPost, "/rest/config/devices", map[string]any{
		"deviceID": srvID, "name": "servidor", "addresses": []string{serverAddr},
	})
	stCall(t, device, http.MethodPost, "/rest/config/folders", map[string]any{
		"id": folder.STFolderID, "label": "Fotos", "path": dir, "type": "sendreceive",
		"devices":         []map[string]string{{"deviceID": srvID}},
		"rescanIntervalS": 2, "fsWatcherEnabled": false,
	})
	waitFor(t, "the first sync", time.Minute, func() bool {
		return exists(filepath.Join(dir, "a.txt")) && exists(filepath.Join(dir, "sub", "b.txt"))
	})
	infos := map[string]os.FileInfo{}
	for _, n := range []string{"a.txt", "sub/b.txt"} {
		infos[n], _ = os.Stat(filepath.Join(dir, n))
	}

	// Its own name, then the folder around it.
	for i, m := range [][3]string{
		{"/Casa/Fotos", "/Casa/Album", "/Casa/Album"},
		{"/Casa", "/Lar", "/Lar/Album"},
	} {
		e.move(m[0], m[1])
		at := e.abs(m[2])
		mine, theirs := "servidor"+string(rune('0'+i))+".txt", "aparelho"+string(rune('0'+i))+".txt"
		writeFile(t, filepath.Join(at, mine), "s")
		writeFile(t, filepath.Join(dir, theirs), "a")
		waitFor(t, "changes to cross after moving "+m[0], time.Minute, func() bool {
			return exists(filepath.Join(dir, mine)) && exists(filepath.Join(at, theirs))
		})
		if exists(e.abs(m[0])) {
			t.Errorf("%s came back", m[0])
		}
	}
	e.at(folder.ID, "/Lar/Album", false, "/Casa/Fotos", "/Casa/Album")
	for n, was := range infos {
		now, err := os.Stat(filepath.Join(dir, n))
		if err != nil || !now.ModTime().Equal(was.ModTime()) || !os.SameFile(was, now) {
			t.Errorf("%s was touched on the device: %v %v", n, now, err)
		}
	}
	cfg, _ := getSTFolder(t, e.engine, folder.STFolderID)
	if cfg == nil || !slices.ContainsFunc(cfg.Devices, func(d struct {
		DeviceID string `json:"deviceID"`
	}) bool {
		return d.DeviceID == devID
	}) {
		t.Errorf("the device left the folder: %+v", cfg)
	}
	if m, _ := filepath.Glob(filepath.Join(dir, "*sync-conflict*")); len(m) > 0 {
		t.Errorf("conflicts: %v", m)
	}
}

// Renamed while the full quota holds it: still held at the new path, and let go
// there once there is room.
func TestHeldFolderIsMovedHeld(t *testing.T) {
	e := newMoveEnv(t)
	if err := os.MkdirAll(e.abs("Fotos"), 0o755); err != nil {
		t.Fatal(err)
	}
	writeFile(t, e.abs("Fotos/a.txt"), strings.Repeat("a", 1000))
	folder, err := e.svc.CreateFolder(e.ctx, e.user, "Fotos", "/Fotos", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatal(err)
	}
	limit := func(bytes uint64, want string) {
		t.Helper()
		u, err := e.st.Users.Get(e.root, false, e.user)
		if err != nil {
			t.Fatal(err)
		}
		u.QuotaBytes = bytes
		if err := e.st.Users.Save(u); err != nil {
			t.Fatal(err)
		}
		quota.Invalidate(e.user)
		e.svc.CheckQuotas(e.ctx)
		if cfg, _ := getSTFolder(t, e.engine, folder.STFolderID); cfg == nil || cfg.Type != want {
			t.Errorf("quota %d: %+v, want %s", bytes, cfg, want)
		}
	}
	limit(500, "sendonly")
	e.move("/Fotos", "/Album")
	limit(500, "sendonly")
	e.at(folder.ID, "/Album", false, "/Fotos")
	limit(1_000_000, "sendreceive")
	e.at(folder.ID, "/Album", false, "/Fotos")
}

// Whatever step the server stops at, the next monitor pass (the first one
// runs as it starts) leaves the folder on one side, running.
func TestInterruptedMoveIsSettled(t *testing.T) {
	e := newMoveEnv(t)
	f, err := e.svc.CreateFolder(e.ctx, e.user, "Fotos", "/Fotos", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatal(err)
	}
	// crash stops MoveSynced at the rename, which happens when done is set.
	crash := func(from, to string, done bool) {
		t.Helper()
		defer func() {
			if recover() == nil {
				t.Fatal("the move did not get to the rename")
			}
			if rec, _ := e.svc.GetFolder(e.user, f.ID); rec.MovingTo != to {
				t.Fatalf("no intent on record: %+v", rec)
			}
		}()
		_, _ = e.svc.MoveSynced(e.ctx, e.user, from, to, func() error {
			if done {
				if err := os.Rename(e.abs(from), e.abs(to)); err != nil {
					t.Fatal(err)
				}
			}
			panic("power cut")
		})
	}

	// Paused, nothing on record.
	stCall(t, e.engine, http.MethodPatch, "/rest/config/folders/"+f.STFolderID, map[string]any{"paused": true})
	e.svc.CheckFolderDisks(e.ctx)
	e.at(f.ID, "/Fotos", false)

	// On record, not renamed: undone.
	crash("/Fotos", "/Album", false)
	e.svc.CheckFolderDisks(e.ctx)
	e.at(f.ID, "/Fotos", false)

	// Renamed: finished. The old address is refused all along.
	crash("/Fotos", "/Album", true)
	if err := e.svc.RefuseFormerPath(e.user, "/Fotos/x"); !errors.Is(err, fbsync.ErrFormerPath) {
		t.Errorf("the old address during a move: %v", err)
	}
	e.svc.CheckFolderDisks(e.ctx)
	e.at(f.ID, "/Album", false, "/Fotos")

	// Finished but for Syncthing, still paused at the old path.
	stCall(t, e.engine, http.MethodPatch, "/rest/config/folders/"+f.STFolderID, map[string]any{"path": e.abs("Fotos"), "paused": true})
	e.svc.CheckFolderDisks(e.ctx)
	e.at(f.ID, "/Album", false, "/Fotos")

	// Another move right after a crash, with no monitor pass in between.
	crash("/Album", "/Capas", true)
	e.move("/Capas", "/Discos")
	e.at(f.ID, "/Discos", false, "/Fotos", "/Album", "/Capas")

	// Paused by the person: moved, and still paused.
	if _, err := e.svc.SetFolderPaused(e.ctx, e.user, f.ID, true); err != nil {
		t.Fatal(err)
	}
	e.move("/Discos", "/Fotos")
	e.svc.CheckFolderDisks(e.ctx)
	e.at(f.ID, "/Fotos", true, "/Album", "/Capas", "/Discos")

	// The rename itself fails: as if it had not been asked.
	broken := errors.New("disk")
	if _, err := e.svc.SetFolderPaused(e.ctx, e.user, f.ID, false); err != nil {
		t.Fatal(err)
	}
	if moved, err := e.svc.MoveSynced(e.ctx, e.user, "/Fotos", "/Outra", func() error { return broken }); !moved || !errors.Is(err, broken) {
		t.Errorf("failed rename: %v %v", moved, err)
	}
	otherDisk := &os.LinkError{Op: "rename", Err: syscall.EXDEV}
	if _, err := e.svc.MoveSynced(e.ctx, e.user, "/Fotos", "/Outra", func() error { return otherDisk }); !errors.Is(err, fbsync.ErrHoldsSyncedFolder) {
		t.Errorf("to another disk: %v", err)
	}
	e.at(f.ID, "/Fotos", false, "/Album", "/Capas", "/Discos")
}

// Renamed while a big file is on its way in each direction: both arrive
// whole, at the new path, and nothing is left at the old one.
func TestMoveDuringABigTransfer(t *testing.T) {
	e := newMoveEnv(t)
	device := newRunningEngine(t)
	serverAddr, deviceAddr := isolate(t, e.engine), isolate(t, device)
	for _, engine := range []*syncthingmgr.Engine{e.engine, device} {
		stCall(t, engine, http.MethodPatch, "/rest/config/options",
			map[string]any{"maxSendKbps": 8000, "limitBandwidthInLan": true})
	}
	big := func(seed byte) []byte {
		b := make([]byte, 64<<20)
		for i := range b {
			b[i] = byte(i>>12)*seed + byte(i)
		}
		return b
	}
	down, up := big(3), big(7)
	if err := os.MkdirAll(e.abs("Fotos"), 0o755); err != nil {
		t.Fatal(err)
	}
	folder, err := e.svc.CreateFolder(e.ctx, e.user, "Fotos", "/Fotos", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatal(err)
	}
	devID, srvID := deviceID(t, device), deviceID(t, e.engine)
	token, err := e.svc.IssuePairingCode(e.user)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := e.svc.PairDevice(e.ctx, token.Code, devID, "Computador", "linux"); err != nil {
		t.Fatal(err)
	}
	stCall(t, e.engine, http.MethodPatch, "/rest/config/devices/"+devID, map[string]any{"addresses": []string{deviceAddr}})
	dir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dir, ".stfolder"), 0o755); err != nil {
		t.Fatal(err)
	}
	writeFile(t, e.abs("Fotos/down.bin"), string(down))
	writeFile(t, filepath.Join(dir, "up.bin"), string(up))
	stCall(t, device, http.MethodPost, "/rest/config/devices", map[string]any{
		"deviceID": srvID, "name": "servidor", "addresses": []string{serverAddr},
	})
	stCall(t, device, http.MethodPost, "/rest/config/folders", map[string]any{
		"id": folder.STFolderID, "label": "Fotos", "path": dir, "type": "sendreceive",
		"devices":         []map[string]string{{"deviceID": srvID}},
		"rescanIntervalS": 2, "fsWatcherEnabled": false,
	})
	waitFor(t, "both transfers to be under way", time.Minute, func() bool {
		return exists(e.abs("Fotos/.syncthing.up.bin.tmp")) && exists(filepath.Join(dir, ".syncthing.down.bin.tmp"))
	})
	e.move("/Fotos", "/Album")
	if exists(e.abs("Album/up.bin")) || exists(filepath.Join(dir, "down.bin")) {
		t.Fatal("a transfer had already ended: the move did not catch it")
	}
	same := func(p string, want []byte) bool {
		got, err := os.ReadFile(p)
		return err == nil && string(got) == string(want)
	}
	waitFor(t, "both files to arrive whole", 90*time.Second, func() bool {
		return same(e.abs("Album/up.bin"), up) && same(filepath.Join(dir, "down.bin"), down)
	})
	if exists(e.abs("Fotos")) {
		t.Error("the old folder came back")
	}
	e.at(folder.ID, "/Album", false, "/Fotos")
}
