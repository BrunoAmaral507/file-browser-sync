package syncthingmgr

import (
	"context"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"syscall"
	"testing"
	"time"
)

// processIsAlive checks liveness by sending the null signal, which performs
// error checking without actually signaling the process (Unix-only — this
// backend targets Linux servers, see docs/decisoes/fork-e-sync.md).
func processIsAlive(pid int) bool {
	proc, err := os.FindProcess(pid)
	if err != nil {
		return false
	}
	return proc.Signal(syscall.Signal(0)) == nil
}

// testBinaryPath locates the binary produced by scripts/build-syncthing.sh
// (dist/syncthing/<goos>-<goarch>/syncthing[.exe]) relative to this package.
// Tests that need it skip instead of failing when it hasn't been built yet,
// since building it is a separate, slow step (see docs/roadmap.md).
func testBinaryPath(t *testing.T) string {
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
	return abs
}

func newTestEngine(t *testing.T) *Engine {
	t.Helper()
	e, err := New(Options{BinaryPath: testBinaryPath(t), HomeDir: t.TempDir()})
	if err != nil {
		t.Fatalf("New: %v", err)
	}
	t.Cleanup(func() { _ = e.Stop() })
	return e
}

func TestEngineStartReportsRunningAndAnswersAuthenticatedRequests(t *testing.T) {
	e := newTestEngine(t)

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if err := e.Start(ctx); err != nil {
		t.Fatalf("Start: %v", err)
	}

	status := e.Status()
	if status.State != StateRunning {
		t.Fatalf("Status().State = %q, want %q", status.State, StateRunning)
	}
	if status.DeviceID == "" {
		t.Error("Status().DeviceID is empty after a successful Start")
	}

	// Client() must authenticate on its own — callers never see or set the
	// API key themselves (see syncthingmgr/client.go: apiKeyTransport).
	client, baseURL := e.Client()
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/rest/system/status", nil)
	resp, err := client.Do(req)
	if err != nil {
		t.Fatalf("authenticated request: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		t.Errorf("authenticated /rest/system/status = %d, want 200", resp.StatusCode)
	}

	var ground struct {
		MyID string `json:"myID"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&ground); err != nil {
		t.Fatalf("decoding /rest/system/status: %v", err)
	}
	if status.DeviceID != ground.MyID {
		t.Errorf("Status().DeviceID = %q, want %q (from /rest/system/status directly)", status.DeviceID, ground.MyID)
	}

	// The whole point of running as a sidecar: the SERVER itself must reject
	// requests without the key, independent of our client always sending it.
	// Dial the same socket directly, bypassing apiKeyTransport, to prove that.
	rawTransport, rawBaseURL := dialTransport(e.network, e.address)
	rawClient := &http.Client{Transport: rawTransport, Timeout: 5 * time.Second}
	unauthedReq, _ := http.NewRequestWithContext(ctx, http.MethodGet, rawBaseURL+"/rest/system/status", nil)
	unauthedResp, err := rawClient.Do(unauthedReq)
	if err != nil {
		t.Fatalf("unauthenticated request: %v", err)
	}
	defer unauthedResp.Body.Close()
	if unauthedResp.StatusCode == http.StatusOK {
		t.Errorf("VULNERABLE: /rest/system/status answered without an API key")
	}
}

func TestEngineStopStopsTheProcess(t *testing.T) {
	e := newTestEngine(t)

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if err := e.Start(ctx); err != nil {
		t.Fatalf("Start: %v", err)
	}

	e.mu.Lock()
	proc := e.cmd.Process
	e.mu.Unlock()

	if err := e.Stop(); err != nil {
		t.Fatalf("Stop: %v", err)
	}

	if got := e.Status().State; got != StateStopped {
		t.Errorf("Status().State after Stop = %q, want %q", got, StateStopped)
	}

	// The OS process should actually be gone, not just forgotten about.
	if processIsAlive(proc.Pid) {
		t.Errorf("VULNERABLE: process pid %d still running after Stop", proc.Pid)
	}
}

func TestEngineRestartsAfterCrash(t *testing.T) {
	e := newTestEngine(t)

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	if err := e.Start(ctx); err != nil {
		t.Fatalf("Start: %v", err)
	}

	e.mu.Lock()
	firstProc := e.cmd.Process
	firstPID := firstProc.Pid
	e.mu.Unlock()

	if err := firstProc.Kill(); err != nil {
		t.Fatalf("killing process for crash simulation: %v", err)
	}

	deadline := time.Now().Add(30 * time.Second)
	for time.Now().Before(deadline) {
		e.mu.Lock()
		state := e.state
		var secondPID int
		if e.cmd != nil && e.cmd.Process != nil {
			secondPID = e.cmd.Process.Pid
		}
		e.mu.Unlock()

		if state == StateRunning && secondPID != 0 && secondPID != firstPID {
			return // supervisor detected the crash and restarted successfully
		}
		time.Sleep(200 * time.Millisecond)
	}
	t.Fatalf("VULNERABLE: engine did not restart the process after it was killed (status=%+v)", e.Status())
}

// Regression: runOnce used to clear e.cmd (and set e.lastErr) under its lock
// the instant it detected the process was gone, but leave e.state at
// StateRunning until supervise's OWN loop got back around to setting
// StateStarting on its next iteration — a Status() call landing in that gap
// reported "ativo" for a process that had already exited. Both are now
// updated together, under the same lock, in runOnce itself, so this
// invariant should never observably break: state and cmd go stale
// atomically, not state first then cmd (or vice versa) a moment later.
func TestEngineNeverReportsRunningWithNoProcess(t *testing.T) {
	e := newTestEngine(t)

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	if err := e.Start(ctx); err != nil {
		t.Fatalf("Start: %v", err)
	}

	e.mu.Lock()
	firstProc := e.cmd.Process
	e.mu.Unlock()

	if err := firstProc.Kill(); err != nil {
		t.Fatalf("killing process for crash simulation: %v", err)
	}

	deadline := time.Now().Add(5 * time.Second)
	for time.Now().Before(deadline) {
		e.mu.Lock()
		state := e.state
		cmdIsNil := e.cmd == nil
		e.mu.Unlock()

		if cmdIsNil && state == StateRunning {
			t.Fatal("VULNERABLE: Status() would report \"ativo\" with no process running")
		}
		if !cmdIsNil {
			return // a new process is already up — window this test targets has passed
		}
		runtime.Gosched() // yield instead of busy-spinning the lock away from supervise
	}
}
