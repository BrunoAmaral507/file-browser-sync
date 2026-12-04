package sync_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"testing"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
)

// A syntactically valid device ID (check digits and all) that belongs to no
// engine here — Syncthing refuses a made-up one. From Syncthing's own docs.
const strayDeviceID = "P56IOI7-MZJNU2Y-IQGDREY-DM2MGTI-MGL3BXN-PQ6W5BM-TBBZ4TJ-XZWICQ2"

func addDeviceDirectly(t *testing.T, e *syncthingmgr.Engine, deviceID, name string) {
	t.Helper()
	client, baseURL := e.Client()
	body, _ := json.Marshal(map[string]any{"deviceID": deviceID, "name": name})
	req, _ := http.NewRequest(http.MethodPost, baseURL+"/rest/config/devices", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("POST device: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		t.Fatalf("POST device: status %d", resp.StatusCode)
	}
}

func configuredDeviceCount(t *testing.T, e *syncthingmgr.Engine) int {
	t.Helper()
	client, baseURL := e.Client()
	req, _ := http.NewRequest(http.MethodGet, baseURL+"/rest/config/devices", nil)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("GET devices: %v", err)
	}
	defer resp.Body.Close()
	var body []map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&body); err != nil {
		t.Fatalf("decoding devices: %v", err)
	}
	return len(body)
}

// A device the engine knows and no DeviceLink claims is invisible to every
// API this product has: nobody can see it and nobody can revoke it. The
// sweep has to find exactly that one — never the server's own device (which
// belongs to no user by design) and never a device someone really paired.
func TestOrphanDevicesFindsOnlyWhatBelongsToNobody(t *testing.T) {
	serverEngine := newRunningEngine(t)
	deviceEngine := newRunningEngine(t)
	svc, userID := newTestService(t, serverEngine, t.TempDir())

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	token, err := svc.IssuePairingCode(userID)
	if err != nil {
		t.Fatalf("IssuePairingCode: %v", err)
	}
	pairedID := deviceID(t, deviceEngine)
	if _, err := svc.PairDevice(ctx, token.Code, pairedID, "Meu Laptop", "linux"); err != nil {
		t.Fatalf("PairDevice: %v", err)
	}

	// Own device + the paired one, and nothing to clean up yet.
	count, err := svc.CountOrphanDevices(ctx)
	if err != nil {
		t.Fatalf("CountOrphanDevices: %v", err)
	}
	if count != 0 {
		t.Fatalf("orphans with everything in order = %d, want 0", count)
	}

	// What a lost DeviceLink leaves behind: a device in the engine that no
	// link names (a restored database, a renamed app, a pairing that died
	// between addDevice and SaveDevice).
	addDeviceDirectly(t, serverEngine, strayDeviceID, "sobra")
	before := configuredDeviceCount(t, serverEngine)

	count, err = svc.CountOrphanDevices(ctx)
	if err != nil {
		t.Fatalf("CountOrphanDevices: %v", err)
	}
	if count != 1 {
		t.Fatalf("orphans = %d, want exactly the stray one", count)
	}

	removed, err := svc.RemoveOrphanDevices(ctx, userID)
	if err != nil {
		t.Fatalf("RemoveOrphanDevices: %v", err)
	}
	if removed != 1 {
		t.Fatalf("removed = %d, want 1", removed)
	}
	if after := configuredDeviceCount(t, serverEngine); after != before-1 {
		t.Fatalf("engine went from %d devices to %d; want exactly one gone", before, after)
	}

	// And the two that belong to someone are still there.
	devices, err := svc.ListDevices(userID)
	if err != nil {
		t.Fatalf("ListDevices: %v", err)
	}
	if len(devices) != 1 {
		t.Fatalf("the owner has %d devices after the sweep, want 1", len(devices))
	}
	count, err = svc.CountOrphanDevices(ctx)
	if err != nil {
		t.Fatalf("CountOrphanDevices: %v", err)
	}
	if count != 0 {
		t.Errorf("orphans after the sweep = %d, want 0", count)
	}
}
