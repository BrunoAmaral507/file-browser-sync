package sync

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

// Syncthing answers 1970-01-01 (not the zero time) for a device that never
// connected — lib/stats/device.go GetLastSeen. Passed on as a real date it
// reached the apps as "sem conectar há 57 anos".
func TestDeviceLastSeenLeavesOutDevicesNeverSeen(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/rest/stats/device" {
			t.Errorf("path = %s", r.URL.Path)
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{
			"NEVER-SEEN": {"lastSeen": "1970-01-01T00:00:00Z"},
			"ZERO-TIME":  {"lastSeen": "0001-01-01T00:00:00Z"},
			"SEEN":       {"lastSeen": "2026-11-10T12:00:00Z"}
		}`))
	}))
	defer srv.Close()

	api := &stAPI{engine: recordingEngine{baseURL: srv.URL}}
	got, err := api.deviceLastSeen(context.Background())
	if err != nil {
		t.Fatalf("deviceLastSeen: %v", err)
	}
	if _, ok := got["NEVER-SEEN"]; ok {
		t.Error("a device never seen must not carry a date")
	}
	if _, ok := got["ZERO-TIME"]; ok {
		t.Error("the zero time must not carry a date either")
	}
	want := time.Date(2026, 11, 10, 12, 0, 0, 0, time.UTC)
	if !got["SEEN"].Equal(want) {
		t.Errorf("SEEN = %v; want %v", got["SEEN"], want)
	}
}
