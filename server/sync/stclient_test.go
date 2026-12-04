package sync

import (
	"context"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"sync"
	"testing"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
)

// testEngine mirrors sync_test's own newRunningEngine — duplicated here
// (rather than exported for reuse) because this file needs package-internal
// access to stAPI/shareFolderWithDevice, which an external _test package
// can't reach.
func testEngine(t *testing.T) *syncthingmgr.Engine {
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

	e, err := syncthingmgr.New(syncthingmgr.Options{BinaryPath: abs, HomeDir: t.TempDir()})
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

func testDeviceID(t *testing.T, e *syncthingmgr.Engine) string {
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
	return status.MyID
}

// Regression: shareFolderWithDevice used to GET a folder's config, append a
// device, and PUT the whole thing back with no locking — two calls racing
// for the SAME folder (sharing it with two different devices) could lose
// one of the two shares, the second PUT overwriting the first's still
// in-flight change with a Devices list that never saw it. A barrier
// releases a burst of calls for two real devices at once, at the level
// right below PairDevice (which adds its own jitter — pairing-code lookup,
// addDevice — that made the same race much harder to hit reliably at the
// service level; see TestPairDeviceConcurrentPairingsBothShareSameFolder in
// service_test.go for that end-to-end version).
func TestShareFolderWithDeviceConcurrentSharesBothSurvive(t *testing.T) {
	engine := testEngine(t)
	deviceEngineA := testEngine(t)
	deviceEngineB := testEngine(t)

	a := &stAPI{engine: engine}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()

	const stFolderID = "race-test-folder"
	if err := a.addFolder(ctx, stFolderID, "Race", t.TempDir(), ModeBidirectional, nil, retention.Default(), 0, false); err != nil {
		t.Fatalf("addFolder: %v", err)
	}

	deviceIDA := testDeviceID(t, deviceEngineA)
	deviceIDB := testDeviceID(t, deviceEngineB)
	if err := a.addDevice(ctx, deviceIDA, "Device A"); err != nil {
		t.Fatalf("addDevice A: %v", err)
	}
	if err := a.addDevice(ctx, deviceIDB, "Device B"); err != nil {
		t.Fatalf("addDevice B: %v", err)
	}

	const burstsPerDevice = 8
	start := make(chan struct{})
	var wg sync.WaitGroup
	errs := make(chan error, burstsPerDevice*2)
	for range burstsPerDevice {
		for _, deviceID := range [2]string{deviceIDA, deviceIDB} {
			wg.Add(1)
			go func(deviceID string) {
				defer wg.Done()
				<-start
				if err := a.shareFolderWithDevice(ctx, stFolderID, deviceID); err != nil {
					errs <- err
				}
			}(deviceID)
		}
	}
	close(start)
	wg.Wait()
	close(errs)
	for err := range errs {
		t.Fatalf("shareFolderWithDevice: %v", err)
	}

	client, baseURL := engine.Client()
	req, _ := http.NewRequest(http.MethodGet, baseURL+"/rest/config/folders/"+stFolderID, nil)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("GET folder config: %v", err)
	}
	defer resp.Body.Close()
	var cfg struct {
		Devices []struct {
			DeviceID string `json:"deviceID"`
		} `json:"devices"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&cfg); err != nil {
		t.Fatalf("decoding folder config: %v", err)
	}
	shared := map[string]bool{}
	for _, d := range cfg.Devices {
		shared[d.DeviceID] = true
	}
	if !shared[deviceIDA] {
		t.Errorf("VULNERABLE: folder not shared with device A after concurrent bursts (lost update)")
	}
	if !shared[deviceIDB] {
		t.Errorf("VULNERABLE: folder not shared with device B after concurrent bursts (lost update)")
	}
}

func TestSortVersionsNewestFirst(t *testing.T) {
	at := func(min int) time.Time { return time.Date(2026, 10, 14, 14, min, 0, 0, time.UTC) }
	vs := []FileVersion{{VersionTime: at(8)}, {VersionTime: at(2)}, {VersionTime: at(10)}, {VersionTime: at(7)}}
	sortVersionsNewestFirst(vs)
	for i, want := range []int{10, 8, 7, 2} {
		if !vs[i].VersionTime.Equal(at(want)) {
			t.Fatalf("vs[%d] = %v, want 14:%02d", i, vs[i].VersionTime, want)
		}
	}
}

// listenPortFrom feeds the port a client dials to reach this server. A
// wrong answer here sends every app back to discovery (or to a relay)
// without any error to show for it, so the odd shapes Syncthing's own
// configuration uses are worth pinning down.
func TestListenPortFromPicksTheTCPPort(t *testing.T) {
	for _, tc := range []struct {
		name  string
		addrs []string
		want  int
	}{
		{"out of the box", []string{"default"}, 22000},
		{"empty", nil, 22000},
		{"explicit", []string{"tcp://0.0.0.0:22001"}, 22001},
		{"443 behind an ALPN router", []string{"tcp://0.0.0.0:443"}, 443},
		// quic:// comes first in a stock config; it is the same port
		// here, but a deployment may publish only TCP.
		{"quic first", []string{"quic://0.0.0.0:22000", "tcp://0.0.0.0:22005"}, 22005},
		{"relay only", []string{"dynamic+https://relays.syncthing.net/endpoint"}, 22000},
		{"no port", []string{"tcp://0.0.0.0"}, 22000},
		{"garbage", []string{"://:::"}, 22000},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := listenPortFrom(tc.addrs); got != tc.want {
				t.Fatalf("listenPortFrom(%v) = %d, want %d", tc.addrs, got, tc.want)
			}
		})
	}
}
