//go:build windows

package syncthingmgr

import (
	"os"
	"os/exec"
)

// No /proc here; the server runs on Linux (see proctree_unix.go). Syncthing is
// started with STMONITORED=yes, so Kill reaches the real instance rather than a
// monitor standing in front of it.
func killTree(cmd *exec.Cmd, _ string) {
	if cmd != nil && cmd.Process != nil {
		_ = cmd.Process.Kill()
	}
}

func killHome(string) {}

func interruptTree(cmd *exec.Cmd) error {
	if cmd.Process == nil {
		return nil
	}
	return cmd.Process.Signal(os.Interrupt)
}
