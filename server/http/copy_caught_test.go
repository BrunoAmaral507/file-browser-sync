//go:build !windows

package fbhttp

import (
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
)

// The copy waits on a named pipe while the folder it writes to is renamed.
func TestCopyCaughtByAMoveLeavesNothingBehind(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.syncFolder("f", "/Casa/Fotos")
	a, home := e.token(1, "a"), filepath.Join(e.root, "a")
	pipe := filepath.Join(home, "Origem", "x")
	mkdirAll(t, filepath.Dir(pipe))
	if err := syscall.Mkfifo(pipe, 0o644); err != nil {
		t.Skip(err)
	}
	type answer struct {
		code int
		body string
	}
	copied := make(chan answer)
	go func() {
		rec := api(a, "PATCH", "/api/resources/Origem?action=copy&destination=%2FCasa%2FFotos%2Fcopia", "")
		copied <- answer{rec.Code, rec.Body.String()}
	}()
	w, err := os.OpenFile(pipe, os.O_WRONLY, 0) // returns once the copy reads it
	if err != nil {
		t.Fatal(err)
	}
	if rec := api(a, "PATCH", move("/Casa/Fotos", "/Casa/Album"), ""); rec.Code != 200 {
		t.Fatalf("move: %d %s", rec.Code, rec.Body)
	}
	_ = w.Close()
	if got := <-copied; got.code != 503 || !strings.Contains(got.body, "(former synced path)") {
		t.Errorf("copy: %+v", got)
	}
	if _, err := os.Stat(filepath.Join(home, "Casa", "Fotos")); err == nil {
		t.Error("the old folder came back")
	}
	if _, err := os.Stat(pipe); err != nil {
		t.Errorf("the original is gone: %v", err)
	}
}
