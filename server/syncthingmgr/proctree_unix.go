//go:build !windows

package syncthingmgr

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
)

// We start Syncthing with STMONITORED=yes, so "serve" runs as a single process
// (see engine.go) and signalling it reaches the real instance. What survives
// that is a leftover from *before*: an instance from an earlier run that was
// SIGKILLed, or whose process died without closing the database, still holds
// the home directory's lock and still answers health checks on the socket — so
// every start died at once on "Failed to acquire lock" while looking healthy, a
// loop seen on the server (≈15,000 starts in 7 minutes). killHome is the guard
// against that, and runs before each start as well as on stop.

func killTree(cmd *exec.Cmd, home string) {
	if cmd != nil && cmd.Process != nil {
		_ = cmd.Process.Kill()
	}
	killHome(home)
}

func interruptTree(cmd *exec.Cmd) error {
	if cmd.Process == nil {
		return nil
	}
	return cmd.Process.Signal(syscall.SIGINT)
}

// killHome SIGKILLs every process whose command line has "--home <home>"
// (Linux /proc; elsewhere it finds nothing). The engine's home is its own
// directory, so this only ever matches its Syncthing instances.
func killHome(home string) {
	for _, pid := range pidsWithHome(home) {
		if pid != os.Getpid() {
			_ = syscall.Kill(pid, syscall.SIGKILL)
		}
	}
}

func pidsWithHome(home string) []int {
	if home == "" {
		return nil
	}
	paths, _ := filepath.Glob("/proc/[0-9]*/cmdline")
	var pids []int
	for _, p := range paths {
		b, err := os.ReadFile(p)
		if err != nil || len(b) == 0 {
			continue
		}
		args := strings.Split(strings.TrimRight(string(b), "\x00"), "\x00")
		for i, a := range args {
			if a == "--home" && i+1 < len(args) && args[i+1] == home {
				var pid int
				for _, c := range filepath.Base(filepath.Dir(p)) {
					pid = pid*10 + int(c-'0')
				}
				pids = append(pids, pid)
				break
			}
		}
	}
	return pids
}
