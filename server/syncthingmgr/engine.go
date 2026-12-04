// Package syncthingmgr manages a Syncthing binary as a supervised subprocess
// and talks to it only through its local REST API — it never imports
// Syncthing's internal Go packages. See docs/decisoes/fork-e-sync.md in the
// project root for why: those packages carry no stability contract across
// releases, and sharing a process would mean a panic in the sync engine take
// down the file-management API alongside it.
package syncthingmgr

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"
)

// State reports the managed process's current lifecycle state.
type State string

const (
	StateStopped  State = "parado"
	StateStarting State = "iniciando"
	StateRunning  State = "ativo"
	StateError    State = "erro"
)

const (
	healthCheckInterval = 5 * time.Second
	// A busy Syncthing (a huge rescan, a host short on memory) can take
	// seconds to answer even its health endpoint; killing it then only adds
	// a restart to the load. 6 × 5 s = half a minute of silence first.
	healthCheckFailuresBeforeAction = 6
	healthCheckTimeout              = 5 * time.Second
	// A process that was healthy for less than this before dying is
	// restarted with backoff, like one that never got healthy — never in
	// a tight loop.
	minHealthyRun        = 30 * time.Second
	startupHealthTimeout = 20 * time.Second
	restartBackoffBase   = time.Second
	restartBackoffMax    = 60 * time.Second
	// After this many consecutive failed restart attempts, the supervisor
	// stops retrying and settles in StateError instead of looping forever —
	// a persistent failure (bad binary, missing permissions) needs a human,
	// not an infinite crash loop.
	maxConsecutiveRestartFailures = 8
)

// Options configures a new Engine.
type Options struct {
	// BinaryPath is the Syncthing binary to run, normally produced by
	// scripts/build-syncthing.sh (never a binary downloaded at runtime).
	BinaryPath string
	// HomeDir holds the process's config, keys, and index database
	// (Syncthing's -home). Created if it does not exist.
	HomeDir string
	// Network/Address override the default address (a unix socket inside
	// HomeDir). Tests and non-Linux platforms may set these explicitly.
	Network string
	Address string
}

// Engine supervises one Syncthing process for its whole lifetime: starting
// it, restarting it with backoff if it dies or stops answering health
// checks, and exposing an HTTP client scoped to its local API.
type Engine struct {
	binaryPath string
	homeDir    string
	network    string
	address    string

	httpClient *http.Client
	// eventsClient shares httpClient's transport (dial + API key) but has no
	// fixed Timeout — /rest/events is a long-poll that legitimately hangs for
	// up to the caller-requested timeout (see PollEvents), which httpClient's
	// 10s Timeout would abort mid-flight.
	eventsClient *http.Client
	baseURL      string

	mu           sync.Mutex
	apiKey       string
	cmd          *exec.Cmd
	state        State
	startedAt    time.Time
	lastErr      error
	restartCount int
	deviceID     string

	logs *logRing

	supervisorCancel context.CancelFunc
	supervisorDone   chan struct{}
}

// New builds an Engine. It does not start the process — call Start.
func New(opts Options) (*Engine, error) {
	if opts.BinaryPath == "" {
		return nil, errors.New("syncthingmgr: BinaryPath is required")
	}
	if opts.HomeDir == "" {
		return nil, errors.New("syncthingmgr: HomeDir is required")
	}

	network, address := opts.Network, opts.Address
	if network == "" {
		network, address = defaultAddress(opts.HomeDir)
	}

	base, baseURL := dialTransport(network, address)

	e := &Engine{
		binaryPath: opts.BinaryPath,
		homeDir:    opts.HomeDir,
		network:    network,
		address:    address,
		baseURL:    baseURL,
		state:      StateStopped,
		logs:       newLogRing(logRingSize),
	}
	transport := &apiKeyTransport{base: base, apiKey: e.apiKeySnapshot}
	e.httpClient = &http.Client{Transport: transport, Timeout: 10 * time.Second}
	e.eventsClient = &http.Client{Transport: transport}
	return e, nil
}

// defaultAddress picks a unix socket inside homeDir on platforms that
// support it well (this backend targets Linux servers — see
// docs/decisoes/fork-e-sync.md), falling back to a loopback TCP port
// elsewhere.
func defaultAddress(homeDir string) (network, address string) {
	if runtime.GOOS == "windows" {
		port, err := freeTCPPort()
		if err != nil {
			port = 8384
		}
		return "tcp", fmt.Sprintf("127.0.0.1:%d", port)
	}
	return "unix", filepath.Join(homeDir, "syncthing-api.sock")
}

func freeTCPPort() (int, error) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	defer l.Close()
	return l.Addr().(*net.TCPAddr).Port, nil
}

func randomAPIKey() (string, error) {
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}

func (e *Engine) apiKeySnapshot() string {
	e.mu.Lock()
	defer e.mu.Unlock()
	return e.apiKey
}

// Status is a point-in-time snapshot of the engine's state, safe to expose
// verbatim to an admin API.
type Status struct {
	State        State     `json:"state"`
	StartedAt    time.Time `json:"startedAt,omitempty"`
	RestartCount int       `json:"restartCount"`
	LastError    string    `json:"lastError,omitempty"`
	// DeviceID is this server's own Syncthing device ID. Unlike a paired
	// device's ID (see sync.DeviceLink), the server's own ID is not a
	// secret to protect from clients — a device pairing with it needs to
	// know it to register the server as a peer on its own side.
	DeviceID string `json:"deviceId,omitempty"`
}

func (e *Engine) Status() Status {
	e.mu.Lock()
	defer e.mu.Unlock()

	s := Status{State: e.state, StartedAt: e.startedAt, RestartCount: e.restartCount, DeviceID: e.deviceID}
	if e.lastErr != nil {
		s.LastError = e.lastErr.Error()
	}
	return s
}

// Start launches the supervisor, which owns the process for as long as the
// Engine lives (crashes and failed health checks are restarted with backoff
// internally). Start blocks until the first launch attempt is confirmed
// healthy, or returns an error if it never becomes healthy within
// startupHealthTimeout — later restarts happen in the background and are
// only visible through Status.
func (e *Engine) Start(ctx context.Context) error {
	e.mu.Lock()
	if e.supervisorCancel != nil {
		e.mu.Unlock()
		return errors.New("syncthingmgr: already started")
	}
	if e.apiKey == "" {
		key, err := randomAPIKey()
		if err != nil {
			e.mu.Unlock()
			return fmt.Errorf("syncthingmgr: generating API key: %w", err)
		}
		e.apiKey = key
	}
	if err := os.MkdirAll(e.homeDir, 0o700); err != nil {
		e.mu.Unlock()
		return fmt.Errorf("syncthingmgr: creating home dir: %w", err)
	}
	e.state = StateStarting
	supervisorCtx, cancel := context.WithCancel(context.WithoutCancel(ctx))
	e.supervisorCancel = cancel
	e.supervisorDone = make(chan struct{})
	e.mu.Unlock()

	ready := make(chan error, 1)
	go e.supervise(supervisorCtx, ready)

	select {
	case err := <-ready:
		return err
	case <-time.After(startupHealthTimeout):
		return fmt.Errorf("syncthingmgr: process did not become healthy within %s", startupHealthTimeout)
	}
}

// Stop signals the supervisor to shut down and waits for the process to
// exit, killing it if it does not within a short grace period.
func (e *Engine) Stop() error {
	e.mu.Lock()
	cancel := e.supervisorCancel
	done := e.supervisorDone
	e.supervisorCancel = nil
	e.mu.Unlock()

	if cancel == nil {
		return nil
	}
	cancel()

	select {
	case <-done:
	case <-time.After(10 * time.Second):
		e.mu.Lock()
		if e.cmd != nil && e.cmd.Process != nil {
			killTree(e.cmd, e.homeDir)
		}
		e.mu.Unlock()
		<-done
	}

	e.mu.Lock()
	e.state = StateStopped
	e.mu.Unlock()
	return nil
}

// Restart forces an immediate restart regardless of health, e.g. for an
// admin-triggered "restart engine" action.
func (e *Engine) Restart(ctx context.Context) error {
	if err := e.Stop(); err != nil {
		return err
	}
	return e.Start(ctx)
}

// supervise owns the process for the engine's whole lifetime: start it,
// report the first successful health check on ready, then keep restarting it
// with backoff (on crash or repeated failed health checks) until ctx is
// canceled or too many consecutive restarts fail.
func (e *Engine) supervise(ctx context.Context, ready chan<- error) {
	defer close(e.supervisorDone)

	// onHealthy (passed into runOnce) fires the moment the FIRST run becomes
	// healthy, not when runOnce returns — runOnce only returns once the
	// process has stopped running, which for a healthy long-lived process is
	// arbitrarily far in the future. Reporting readiness has to be a callback
	// fired mid-run, not a value handed back at the end of it. sync.Once
	// guards it because later restarts must not resend on an unread channel.
	var once sync.Once
	reportReady := func(err error) {
		once.Do(func() {
			select {
			case ready <- err:
			default:
			}
		})
	}

	backoff := restartBackoffBase
	consecutiveFailures := 0
	first := true

	for {
		if ctx.Err() != nil {
			reportReady(ctx.Err())
			return
		}

		if !first {
			e.mu.Lock()
			e.restartCount++
			e.state = StateStarting
			e.mu.Unlock()
		}
		first = false

		var healthyAt time.Time
		startErr := e.runOnce(ctx, func() {
			healthyAt = time.Now()
			reportReady(nil)
		})
		if startErr != nil {
			reportReady(startErr)
			consecutiveFailures++
			e.mu.Lock()
			e.lastErr = startErr
			e.mu.Unlock()

			if consecutiveFailures >= maxConsecutiveRestartFailures {
				e.mu.Lock()
				e.state = StateError
				e.mu.Unlock()
				return
			}
			if !sleepOrDone(ctx, backoff) {
				return
			}
			backoff = nextBackoff(backoff)
			continue
		}

		// runOnce only returns nil once a healthy process has stopped being
		// healthy (crashed or failed repeated checks) — loop back and
		// restart it, unless we were asked to stop. A run that stayed
		// healthy for a while resets the failure streak: it wasn't a
		// startup problem, so the next attempt shouldn't inherit the
		// backoff. One that died right away waits first (minHealthyRun).
		if ctx.Err() != nil {
			return
		}
		if time.Since(healthyAt) < minHealthyRun {
			// Died right after looking healthy: wait before the next try.
			if !sleepOrDone(ctx, backoff) {
				return
			}
			backoff = nextBackoff(backoff)
			continue
		}
		consecutiveFailures = 0
		backoff = restartBackoffBase
	}
}

func nextBackoff(cur time.Duration) time.Duration {
	next := cur * 2
	if next > restartBackoffMax {
		return restartBackoffMax
	}
	return next
}

func sleepOrDone(ctx context.Context, d time.Duration) bool {
	select {
	case <-time.After(d):
		return true
	case <-ctx.Done():
		return false
	}
}

// runOnce starts the process, waits for it to become healthy (calling
// onHealthy the moment it does, not when this function returns — a healthy
// long-lived process keeps this function running far into the future), then
// blocks until either the process exits on its own or health checks fail
// repeatedly (in which case it kills the process itself). The returned error
// is non-nil only when the process never became healthy in the first place;
// a process that started fine and later died is reported via a nil return,
// letting the caller's loop decide whether to restart.
func (e *Engine) runOnce(ctx context.Context, onHealthy func()) error {
	guiAddress := e.network + "://" + e.address
	//nolint:gosec // BinaryPath is operator-configured (build output), not request input.
	cmd := exec.CommandContext(ctx, e.binaryPath, "serve",
		"--home", e.homeDir,
		"--gui-address", guiAddress,
		"--no-browser", "--no-restart", "--no-upgrade", "--no-port-probing",
	)
	// STMONITORED: run as a single process. Without it, "syncthing serve" is a
	// monitor plus the real instance as its child — even with --no-restart —
	// and killing the one we started could leave the child holding the home
	// directory's lock while still answering health checks (≈15,000 restarts in
	// 7 minutes on the server, 2026-10-22). The monitor only adds restart on
	// crash (already off), panic reporting to Syncthing's own servers, and
	// stdout capture for those reports; the inner process handles SIGINT/SIGTERM
	// itself (cmd/syncthing/main.go setupSignalHandling) and closes the database
	// on the way out.
	cmd.Env = append(os.Environ(), "STGUIAPIKEY="+e.apiKeySnapshot(), "STMONITORED=yes")
	cmd.Stdout = &prefixedLogWriter{prefix: "[syncthing] ", ring: e.logs}
	cmd.Stderr = &prefixedLogWriter{prefix: "[syncthing] ", ring: e.logs}
	cmd.Cancel = func() error { return interruptTree(cmd) }
	cmd.WaitDelay = 5 * time.Second

	// A leftover instance of ours (see proctree_unix.go) would hold the
	// lock and make this start die at once.
	killHome(e.homeDir)
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("starting process: %w", err)
	}

	e.mu.Lock()
	e.cmd = cmd
	e.startedAt = time.Now()
	e.mu.Unlock()

	processExited := make(chan error, 1)
	go func() { processExited <- cmd.Wait() }()

	if err := e.waitHealthy(ctx, startupHealthTimeout); err != nil {
		killTree(cmd, e.homeDir)
		<-processExited
		e.mu.Lock()
		e.cmd = nil
		e.mu.Unlock()
		return fmt.Errorf("waiting for health: %w", err)
	}

	deviceID, err := e.fetchDeviceID(ctx)
	if err != nil {
		killTree(cmd, e.homeDir)
		<-processExited
		e.mu.Lock()
		e.cmd = nil
		e.mu.Unlock()
		return fmt.Errorf("fetching device ID: %w", err)
	}

	e.mu.Lock()
	e.state = StateRunning
	e.deviceID = deviceID
	e.mu.Unlock()
	onHealthy()

	ticker := time.NewTicker(healthCheckInterval)
	defer ticker.Stop()
	consecutiveFailures := 0

	for {
		select {
		case waitErr := <-processExited:
			// The monitor died on its own; its child (the real instance)
			// may still be running with the lock — take the group down too.
			killTree(cmd, e.homeDir)
			e.mu.Lock()
			// Set the instant the process is known dead, not left at
			// StateRunning until supervise's own loop gets back around to
			// it (its next iteration is where this would otherwise first
			// update) — a Status() call landing in that gap used to report
			// "ativo" for an already-dead process. StateStarting because
			// supervise's nil return here always retries immediately.
			e.state = StateStarting
			e.lastErr = waitErr
			e.cmd = nil
			e.mu.Unlock()
			return nil

		case <-ticker.C:
			if e.isHealthy(ctx) {
				consecutiveFailures = 0
				continue
			}
			consecutiveFailures++
			if consecutiveFailures < healthCheckFailuresBeforeAction {
				continue
			}
			killTree(cmd, e.homeDir)
			<-processExited
			e.mu.Lock()
			e.state = StateStarting
			e.lastErr = errors.New("health checks failed repeatedly")
			e.cmd = nil
			e.mu.Unlock()
			return nil

		case <-ctx.Done():
			<-processExited
			e.mu.Lock()
			// StateStopped, not StateStarting: this path only runs when the
			// caller (Stop()) asked to shut down, so no restart follows —
			// Stop() itself sets this same state right after, but only once
			// supervise has fully exited, which can lag behind by however
			// long the process took to die.
			e.state = StateStopped
			e.cmd = nil
			e.mu.Unlock()
			return nil
		}
	}
}

func (e *Engine) waitHealthy(ctx context.Context, timeout time.Duration) error {
	deadline := time.Now().Add(timeout)
	for time.Now().Before(deadline) {
		if e.isHealthy(ctx) {
			return nil
		}
		if !sleepOrDone(ctx, 200*time.Millisecond) {
			return ctx.Err()
		}
	}
	return errors.New("timed out")
}

// fetchDeviceID reads this server's own Syncthing device ID via the
// authenticated REST API — called once, right after the process becomes
// healthy, since the ID is stable for the process's lifetime.
func (e *Engine) fetchDeviceID(ctx context.Context) (string, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, e.baseURL+"/rest/system/status", nil)
	if err != nil {
		return "", err
	}
	resp, err := e.httpClient.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("status %d", resp.StatusCode)
	}

	var status struct {
		MyID string `json:"myID"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&status); err != nil {
		return "", err
	}
	if status.MyID == "" {
		return "", errors.New("empty myID in status response")
	}
	return status.MyID, nil
}

func (e *Engine) isHealthy(ctx context.Context) bool {
	reqCtx, cancel := context.WithTimeout(ctx, healthCheckTimeout)
	defer cancel()

	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, e.baseURL+"/rest/noauth/health", nil)
	if err != nil {
		return false
	}
	resp, err := e.httpClient.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, resp.Body)
	return resp.StatusCode == http.StatusOK
}

// prefixedLogWriter forwards each line the subprocess writes to the standard
// logger, tagged so it is distinguishable from the backend's own log lines,
// and also keeps a bounded in-memory copy (ring) for the admin logs endpoint
// — the standard logger itself retains nothing queryable.
type prefixedLogWriter struct {
	prefix string
	ring   *logRing
}

func (w *prefixedLogWriter) Write(p []byte) (int, error) {
	log.Print(w.prefix, string(p))
	if w.ring != nil {
		for _, line := range strings.Split(strings.TrimRight(string(p), "\n"), "\n") {
			if line != "" {
				w.ring.add(w.prefix + line)
			}
		}
	}
	return len(p), nil
}

// logRingSize caps memory use and matches "enough to debug a recent crash",
// not "enough for an audit trail" — RecentLogs is a troubleshooting aid, not
// a durable log store (that would need its own persistence, out of scope
// here; see docs/roadmap.md Fase 5).
const logRingSize = 500

// logRing is a fixed-capacity circular buffer of log lines, safe for
// concurrent use by the subprocess's stdout/stderr writers and by whatever
// goroutine serves the admin logs endpoint.
type logRing struct {
	mu    sync.Mutex
	lines []string
	next  int
	full  bool
}

func newLogRing(capacity int) *logRing {
	return &logRing{lines: make([]string, capacity)}
}

func (r *logRing) add(line string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.lines[r.next] = line
	r.next = (r.next + 1) % len(r.lines)
	if r.next == 0 {
		r.full = true
	}
}

// snapshot returns the retained lines in chronological order (oldest first).
func (r *logRing) snapshot() []string {
	r.mu.Lock()
	defer r.mu.Unlock()

	if !r.full {
		out := make([]string, r.next)
		copy(out, r.lines[:r.next])
		return out
	}
	out := make([]string, len(r.lines))
	copy(out, r.lines[r.next:])
	copy(out[len(r.lines)-r.next:], r.lines[:r.next])
	return out
}

// RecentLogs returns the Syncthing subprocess's most recent stdout/stderr
// lines (oldest first), for an admin troubleshooting endpoint.
func (e *Engine) RecentLogs() []string {
	return e.logs.snapshot()
}
