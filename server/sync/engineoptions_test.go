package sync

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
)

// recordingEngine hands out a real client pointed at a test server, so a
// test sees the exact request this package sends Syncthing.
type recordingEngine struct {
	engineClient
	baseURL string
}

func (e recordingEngine) Client() (*http.Client, string) { return &http.Client{}, e.baseURL }

type capturedRequest struct {
	method string
	path   string
	body   map[string]any
}

func captureOptions(t *testing.T, opts EngineOptions) capturedRequest {
	t.Helper()
	var got capturedRequest
	seen := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seen++
		raw, _ := io.ReadAll(r.Body)
		got = capturedRequest{method: r.Method, path: r.URL.Path}
		if err := json.Unmarshal(raw, &got.body); err != nil {
			t.Errorf("body is not JSON: %v (%s)", err, raw)
		}
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	svc := &Service{st: &stAPI{engine: recordingEngine{baseURL: srv.URL}}}
	if err := svc.EnsureEngineOptions(context.Background(), opts); err != nil {
		t.Fatalf("EnsureEngineOptions: %v", err)
	}
	if seen != 1 {
		t.Fatalf("Syncthing was called %d times; want exactly 1", seen)
	}
	return got
}

// The defaults: no public infrastructure at all, and Syncthing's own
// listen addresses left alone.
func TestEnsureEngineOptionsKeepsEverythingOffThePublicNetwork(t *testing.T) {
	got := captureOptions(t, EngineOptions{})

	// PUT would start from a defaults-filled OptionsConfiguration and
	// reset every option this body does not name (confighandler.go).
	if got.method != http.MethodPatch {
		t.Errorf("method = %s; want PATCH — a PUT resets the other options", got.method)
	}
	if got.path != "/rest/config/options" {
		t.Errorf("path = %s; want /rest/config/options", got.path)
	}
	for field, want := range map[string]any{
		"globalAnnounceEnabled": false,
		"relaysEnabled":         false,
		"natEnabled":            false,
		"crashReportingEnabled": false,
		// Not 0: that is "not asked yet", and Syncthing keeps prompting.
		"urAccepted": float64(-1),
	} {
		if got.body[field] != want {
			t.Errorf("%s = %v; want %v", field, got.body[field], want)
		}
	}
	// Syncthing's default is the literal "default", not an address.
	// Sending "listenAddresses" at all with no port chosen would replace
	// it — with an empty list, leaving the server listening nowhere.
	if _, ok := got.body["listenAddresses"]; ok {
		t.Errorf("listenAddresses was sent (%v) with no port configured; "+
			"that overwrites Syncthing's \"default\"", got.body["listenAddresses"])
	}
}

// A chosen port reaches both protocols. The clients need no configuring:
// they read it back from the server (SyncListenPort).
func TestEnsureEngineOptionsAppliesTheChosenPort(t *testing.T) {
	got := captureOptions(t, EngineOptions{ListenPort: 443})

	addrs, ok := got.body["listenAddresses"].([]any)
	if !ok {
		t.Fatalf("listenAddresses = %#v; want a list", got.body["listenAddresses"])
	}
	want := []string{"tcp://0.0.0.0:443", "quic://0.0.0.0:443"}
	if len(addrs) != len(want) {
		t.Fatalf("listenAddresses = %v; want %v", addrs, want)
	}
	for i, w := range want {
		if addrs[i] != w {
			t.Errorf("listenAddresses[%d] = %v; want %s", i, addrs[i], w)
		}
	}
	// What the app reads must agree with what was just configured,
	// otherwise clients dial a port nothing listens on.
	if port := listenPortFrom([]string{"tcp://0.0.0.0:443", "quic://0.0.0.0:443"}); port != 443 {
		t.Errorf("listenPortFrom of the addresses we set = %d; want 443", port)
	}
}

// The escape hatch for a deployment whose sync port is not reachable from
// outside: without the public servers it would have no remote sync at all.
func TestEnsureEngineOptionsCanOptBackIntoThePublicServers(t *testing.T) {
	got := captureOptions(t, EngineOptions{UsePublicServers: true})

	if got.body["globalAnnounceEnabled"] != true || got.body["relaysEnabled"] != true {
		t.Errorf("globalAnnounceEnabled/relaysEnabled = %v/%v; want both true",
			got.body["globalAnnounceEnabled"], got.body["relaysEnabled"])
	}
	if got.body["natEnabled"] != true {
		t.Errorf("natEnabled = %v; want true", got.body["natEnabled"])
	}
	// Reporting to the Syncthing project is never part of the bargain.
	if got.body["crashReportingEnabled"] != false || got.body["urAccepted"] != float64(-1) {
		t.Errorf("crash/usage reporting = %v/%v; want them off even here",
			got.body["crashReportingEnabled"], got.body["urAccepted"])
	}
}
