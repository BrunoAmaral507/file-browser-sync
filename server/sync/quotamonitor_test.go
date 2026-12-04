package sync_test

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// stCall sends one REST call to a test engine and fails the test on error.
func stCall(t *testing.T, e *syncthingmgr.Engine, method, path string, body any) {
	t.Helper()
	client, baseURL := e.Client()
	var buf bytes.Buffer
	if body != nil {
		if err := json.NewEncoder(&buf).Encode(body); err != nil {
			t.Fatal(err)
		}
	}
	req, _ := http.NewRequest(method, baseURL+path, &buf)
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("%s %s: %v", method, path, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		t.Fatalf("%s %s: status %d", method, path, resp.StatusCode)
	}
}

// freePort is a TCP port free on 127.0.0.1 right now.
func freePort(t *testing.T) int {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	return l.Addr().(*net.TCPAddr).Port
}

// isolate makes a test engine listen only on its own loopback port and
// skip discovery, relays and NAT — two of them find each other by explicit
// address, and nothing else on this machine is involved.
func isolate(t *testing.T, e *syncthingmgr.Engine) string {
	t.Helper()
	addr := fmt.Sprintf("tcp://127.0.0.1:%d", freePort(t))
	stCall(t, e, http.MethodPatch, "/rest/config/options", map[string]any{
		"listenAddresses":       []string{addr},
		"globalAnnounceEnabled": false,
		"localAnnounceEnabled":  false,
		"relaysEnabled":         false,
		"natEnabled":            false,
	})
	return addr
}

func waitFor(t *testing.T, what string, timeout time.Duration, cond func() bool) {
	t.Helper()
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if cond() {
			return
		}
		time.Sleep(500 * time.Millisecond)
	}
	t.Fatalf("timed out waiting for: %s", what)
}

func exists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}

// With the quota full, a held folder keeps applying what the device
// DELETES (into the Lixeira) while what it ADDS waits; once there is room
// the folder is let go and the addition arrives. Two real Syncthings: the
// server's and one standing in for the desktop app's.
func TestHeldFolderAppliesDeletionsButNotAdditions(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngine := newRunningEngine(t)
	serverAddr := isolate(t, serverEngine)
	deviceAddr := isolate(t, deviceEngine)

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
	svc := fbsync.NewService(st.Sync, st.Users, userScope, false, serverEngine)

	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	// The real loop, with its safety-net tick out of the way: what follows
	// must happen because of the device's index update and of emptying the
	// Lixeira, not because of a timer.
	go svc.RunQuotaHold(ctx, time.Hour)

	serverDir := filepath.Join(userScope, "docs")
	if err := os.MkdirAll(serverDir, 0o755); err != nil {
		t.Fatal(err)
	}
	// Bigger than what is added later: emptying the Lixeira must make
	// room for it (a release now also needs the pending download to fit).
	writeFile(t, filepath.Join(serverDir, "velho.txt"), strings.Repeat("conteúdo antigo ", 40))
	if err := os.MkdirAll(filepath.Join(serverDir, "pasta", "sub"), 0o755); err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(serverDir, "pasta", "a.txt"), "a")
	writeFile(t, filepath.Join(serverDir, "pasta", "sub", "b.txt"), "b")
	folder, err := svc.CreateFolder(ctx, user.ID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}

	// Pair: the server learns the device (and shares the folder); the
	// device learns the server and the folder, each at its loopback port.
	devID := deviceID(t, deviceEngine)
	srvID := deviceID(t, serverEngine)
	token, err := svc.IssuePairingCode(user.ID)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := svc.PairDevice(ctx, token.Code, devID, "Computador", "linux"); err != nil {
		t.Fatalf("PairDevice: %v", err)
	}
	stCall(t, serverEngine, http.MethodPatch, "/rest/config/devices/"+devID, map[string]any{"addresses": []string{deviceAddr}})
	deviceDir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(deviceDir, ".stfolder"), 0o755); err != nil {
		t.Fatal(err)
	}
	stCall(t, deviceEngine, http.MethodPost, "/rest/config/devices", map[string]any{
		"deviceID": srvID, "name": "servidor", "addresses": []string{serverAddr},
	})
	stCall(t, deviceEngine, http.MethodPost, "/rest/config/folders", map[string]any{
		"id": folder.STFolderID, "label": "Docs", "path": deviceDir, "type": "sendreceive",
		"devices":         []map[string]string{{"deviceID": srvID}},
		"rescanIntervalS": 2, "fsWatcherEnabled": false,
	})
	waitFor(t, "the device to receive the files", time.Minute, func() bool {
		return exists(filepath.Join(deviceDir, "velho.txt")) &&
			exists(filepath.Join(deviceDir, "pasta", "sub", "b.txt"))
	})

	// The quota fills up: the folder is held, not paused.
	stored, err := st.Users.Get(userScope, false, user.ID)
	if err != nil {
		t.Fatal(err)
	}
	quota.Invalidate(user.ID)
	used, err := quota.Usage(user.ID, stored.Fs)
	if err != nil {
		t.Fatal(err)
	}
	user.QuotaBytes = used
	if err := st.Users.Update(user, "QuotaBytes"); err != nil {
		t.Fatal(err)
	}
	quota.Invalidate(user.ID)
	svc.CheckQuotas(ctx)
	got, _ := svc.GetFolder(user.ID, folder.ID)
	if !got.QuotaHeld || got.Paused {
		t.Fatalf("full quota: held=%v paused=%v, want held and not paused", got.QuotaHeld, got.Paused)
	}
	if cfg, _ := getSTFolder(t, serverEngine, folder.STFolderID); cfg == nil || cfg.Type != "sendonly" {
		t.Fatalf("held folder should run send-only on the server, got %+v", cfg)
	}

	// On the computer: delete one file, add another.
	if err := os.Remove(filepath.Join(deviceDir, "velho.txt")); err != nil {
		t.Fatal(err)
	}
	if err := os.RemoveAll(filepath.Join(deviceDir, "pasta")); err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(deviceDir, "novo.txt"), "arquivo novo que não cabe")
	stCall(t, deviceEngine, http.MethodPost, "/rest/db/scan?folder="+folder.STFolderID, nil)

	deletedAt := time.Now()
	waitFor(t, "the deletions to reach the server", time.Minute, func() bool {
		return !exists(filepath.Join(serverDir, "velho.txt")) &&
			!exists(filepath.Join(serverDir, "pasta"))
	})
	took := time.Since(deletedAt)
	t.Logf("deletions applied %v after the scan", took)
	if took > 15*time.Second {
		t.Errorf("deletions took %v to apply; they should follow the device's index update", took)
	}
	items, err := svc.ListTrash(user.ID)
	if err != nil || len(items) != 3 {
		t.Fatalf("the 3 deleted files should be in the Lixeira: %+v (err %v)", items, err)
	}
	time.Sleep(3 * time.Second) // give an addition every chance to slip in
	if exists(filepath.Join(serverDir, "novo.txt")) {
		t.Fatal("an addition got in while the quota was full")
	}

	// Emptying the Lixeira frees the space: the folder is let go at once
	// (no waiting for the minute tick), and what waited arrives.
	if _, err := svc.EmptyTrash(user.ID); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "the folder to be let go after emptying the Lixeira", 10*time.Second, func() bool {
		got, _ := svc.GetFolder(user.ID, folder.ID)
		return got != nil && !got.QuotaHeld
	})
	if cfg, _ := getSTFolder(t, serverEngine, folder.STFolderID); cfg == nil || cfg.Type != "sendreceive" {
		t.Fatalf("let-go folder should be send-receive again, got %+v", cfg)
	}
	waitFor(t, "the waiting addition to arrive", time.Minute, func() bool {
		return exists(filepath.Join(serverDir, "novo.txt"))
	})

	// Once let go nothing comes back and nothing conflicts: both sides
	// agree the deleted files are gone.
	time.Sleep(5 * time.Second)
	for _, dir := range []string{serverDir, deviceDir} {
		if exists(filepath.Join(dir, "velho.txt")) || exists(filepath.Join(dir, "pasta")) {
			t.Errorf("a deleted file came back in %s", dir)
		}
		matches, _ := filepath.Glob(filepath.Join(dir, "*sync-conflict*"))
		if len(matches) > 0 {
			t.Errorf("conflict copies in %s: %v", dir, matches)
		}
	}
	if !exists(filepath.Join(deviceDir, "novo.txt")) {
		t.Error("the device lost its own new file")
	}
}

// A folder whose type in Syncthing drifted from what the server recorded
// (seen live: released, yet left "sendonly" — it never received again) is
// put back on the next quota pass.
func TestCheckQuotasCorrectsFolderTypeDrift(t *testing.T) {
	engine := newRunningEngine(t)
	userScope := t.TempDir()
	svc, userID := newTestService(t, engine, userScope)
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	folder, err := svc.CreateFolder(ctx, userID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	stCall(t, engine, http.MethodPatch, "/rest/config/folders/"+folder.STFolderID, map[string]string{"type": "sendonly"})
	if cfg, _ := getSTFolder(t, engine, folder.STFolderID); cfg == nil || cfg.Type != "sendonly" {
		t.Fatalf("setup: want the drifted sendonly, got %+v", cfg)
	}
	svc.CheckQuotas(ctx)
	if cfg, _ := getSTFolder(t, engine, folder.STFolderID); cfg == nil || cfg.Type != "sendreceive" {
		t.Fatalf("after CheckQuotas: type %+v, want sendreceive (not held, bidirectional)", cfg)
	}
}

// What a device announces is checked before the server downloads it: a
// file that does not fit never arrives (it used to land whole and only
// then hold the folder), what fits arrives without holding anything, and
// the held file comes in once the quota allows it.
func TestIncomingTooBigIsSkippedAndTheRestStillArrives(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngine := newRunningEngine(t)
	serverAddr := isolate(t, serverEngine)
	deviceAddr := isolate(t, deviceEngine)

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
	svc := fbsync.NewService(st.Sync, st.Users, userScope, false, serverEngine)
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	go svc.RunQuotaHold(ctx, time.Hour) // the event path only, no timer

	serverDir := filepath.Join(userScope, "docs")
	if err := os.MkdirAll(serverDir, 0o755); err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(serverDir, "base.txt"), "base")
	folder, err := svc.CreateFolder(ctx, user.ID, "Docs", "docs", fbsync.ModeBidirectional, 0, 0, false)
	if err != nil {
		t.Fatalf("CreateFolder: %v", err)
	}
	devID := deviceID(t, deviceEngine)
	srvID := deviceID(t, serverEngine)
	token, err := svc.IssuePairingCode(user.ID)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := svc.PairDevice(ctx, token.Code, devID, "Computador", "linux"); err != nil {
		t.Fatalf("PairDevice: %v", err)
	}
	stCall(t, serverEngine, http.MethodPatch, "/rest/config/devices/"+devID, map[string]any{"addresses": []string{deviceAddr}})
	deviceDir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(deviceDir, ".stfolder"), 0o755); err != nil {
		t.Fatal(err)
	}
	stCall(t, deviceEngine, http.MethodPost, "/rest/config/devices", map[string]any{
		"deviceID": srvID, "name": "servidor", "addresses": []string{serverAddr},
	})
	stCall(t, deviceEngine, http.MethodPost, "/rest/config/folders", map[string]any{
		"id": folder.STFolderID, "label": "Docs", "path": deviceDir, "type": "sendreceive",
		"devices":         []map[string]string{{"deviceID": srvID}},
		"rescanIntervalS": 2, "fsWatcherEnabled": false,
	})
	waitFor(t, "the device to receive the folder", time.Minute, func() bool {
		return exists(filepath.Join(deviceDir, "base.txt"))
	})

	// About 1 MB of room.
	stored, err := st.Users.Get(userScope, false, user.ID)
	if err != nil {
		t.Fatal(err)
	}
	quota.Invalidate(user.ID)
	used, err := quota.Usage(user.ID, stored.Fs)
	if err != nil {
		t.Fatal(err)
	}
	setQuota := func(q uint64) {
		user.QuotaBytes = q
		if err := st.Users.Update(user, "QuotaBytes"); err != nil {
			t.Fatal(err)
		}
		quota.Invalidate(user.ID)
	}
	setQuota(used + 1<<20)
	// Push the budget to Syncthing now. The event path does it too, but
	// the pull starts right after the index, so a test that relies on that
	// race is a flaky test.
	svc.CheckQuotas(ctx)

	// What fits comes in, nothing held.
	writeFile(t, filepath.Join(deviceDir, "pequeno.txt"), "cabe")
	stCall(t, deviceEngine, http.MethodPost, "/rest/db/scan?folder="+folder.STFolderID, nil)
	waitFor(t, "the small file to arrive", time.Minute, func() bool {
		return exists(filepath.Join(serverDir, "pequeno.txt"))
	})
	if got, _ := svc.GetFolder(user.ID, folder.ID); got.QuotaHeld {
		t.Fatal("a file that fits held the folder")
	}

	// 5 MB with ~1 MB of room, announced together with another small file:
	// Syncthing refuses the big one file by file (our patch 0002) and the
	// small one behind it still arrives. Holding the whole folder, which is
	// what this used to do, would have blocked both.
	big := make([]byte, 5<<20)
	for i := range big {
		big[i] = byte(i * 7)
	}
	if err := os.WriteFile(filepath.Join(deviceDir, "grande.bin"), big, 0o644); err != nil {
		t.Fatal(err)
	}
	writeFile(t, filepath.Join(deviceDir, "atras-do-grande.txt"), "também cabe")
	stCall(t, deviceEngine, http.MethodPost, "/rest/db/scan?folder="+folder.STFolderID, nil)

	waitFor(t, "the small file queued with the big one to arrive", time.Minute, func() bool {
		return exists(filepath.Join(serverDir, "atras-do-grande.txt"))
	})
	if exists(filepath.Join(serverDir, "grande.bin")) {
		t.Fatal("the file that does not fit arrived")
	}
	if got, _ := svc.GetFolder(user.ID, folder.ID); got.QuotaHeld {
		t.Fatal("the folder was held: the point is that it no longer has to be")
	}

	// Room for it: the next pull brings it.
	setQuota(used + 20<<20)
	svc.CheckQuotas(ctx)
	stCall(t, deviceEngine, http.MethodPost, "/rest/db/scan?folder="+folder.STFolderID, nil)
	waitFor(t, "the big file to arrive once there is room", 2*time.Minute, func() bool {
		b, err := os.ReadFile(filepath.Join(serverDir, "grande.bin"))
		return err == nil && len(b) == len(big)
	})
}
