//go:build linux

package syncthingmgr

import (
	"context"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// Regression (seen on the server, ≈15,000 restarts in 7 minutes): a busy
// Syncthing stopped answering its health checks, the supervisor killed it, and
// the instance lived on with the home directory's lock — answering health
// checks again, so every restart died at once ("Failed to acquire lock") while
// looking healthy. A tight loop.
//
// Back then "serve" was a monitor with the real instance as its child, and the
// kill reached only the monitor; we now start it with STMONITORED=yes, so there
// is one process and the kill lands on it. This test therefore freezes the
// process we started. Afterwards exactly one instance must run, and stay up.
func TestEngineHungInstanceLeavesNoOrphan(t *testing.T) {
	e := newTestEngine(t)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	if err := e.Start(ctx); err != nil {
		t.Fatalf("Start: %v", err)
	}
	e.mu.Lock()
	instance := e.cmd.Process.Pid
	e.mu.Unlock()
	if n := countInstances(t, e.homeDir); n != 1 {
		t.Fatalf("%d syncthing processes for this home right after Start, want 1 (STMONITORED)", n)
	}

	// The instance hangs for good (as a busy one did on the server): it stops
	// answering, and — frozen — never acts on a signal either.
	if err := syscall.Kill(instance, syscall.SIGSTOP); err != nil {
		t.Fatalf("SIGSTOP: %v", err)
	}
	t.Cleanup(func() { _ = syscall.Kill(instance, syscall.SIGKILL) })

	// The supervisor must replace it: the frozen one killed (it holds the
	// lock), a new one running — not a loop, not "erro".
	deadline := time.Now().Add(2 * time.Minute)
	for time.Now().Before(deadline) {
		st := e.Status()
		if st.State == StateRunning && st.RestartCount > 0 && !alive(instance) {
			break
		}
		time.Sleep(time.Second)
	}
	st := e.Status()
	if alive(instance) {
		t.Fatalf("the frozen instance %d is still alive, holding the lock (status %+v)", instance, st)
	}
	if st.State != StateRunning {
		t.Fatalf("not running again: %+v", st)
	}
	before := st.RestartCount
	time.Sleep(15 * time.Second)
	if after := e.Status().RestartCount; after != before {
		t.Fatalf("restarting in a loop: %d → %d", before, after)
	}
	if n := countInstances(t, e.homeDir); n != 1 { // one process, no monitor
		t.Fatalf("%d syncthing processes for this home, want 1", n)
	}
	if err := e.Stop(); err != nil {
		t.Fatalf("Stop: %v", err)
	}
	time.Sleep(time.Second)
	if n := countInstances(t, e.homeDir); n != 0 {
		t.Fatalf("%d syncthing processes left after Stop", n)
	}
}

// alive is false for a process that is gone or a zombie.
func alive(pid int) bool {
	b, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/stat")
	return err == nil && !strings.Contains(string(b), ") Z ")
}

func countInstances(t *testing.T, home string) int {
	t.Helper()
	dirs, _ := filepath.Glob("/proc/[0-9]*/cmdline")
	n := 0
	for _, d := range dirs {
		b, err := os.ReadFile(d)
		if err != nil || len(b) == 0 {
			continue
		}
		stat, err := os.ReadFile(filepath.Join(filepath.Dir(d), "stat"))
		if err == nil && strings.Contains(string(stat), ") Z ") {
			continue // a zombie holds nothing
		}
		args := strings.Split(strings.TrimRight(string(b), "\x00"), "\x00")
		for i, a := range args {
			if a == "--home" && i+1 < len(args) && args[i+1] == home {
				n++
				break
			}
		}
	}
	return n
}
