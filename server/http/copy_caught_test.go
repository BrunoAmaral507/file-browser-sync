//go:build !windows

package fbhttp

import (
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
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

// Merging into a folder that exists copies, and used to remove the source even
// when the copy had landed at the old address.
func TestMoveCaughtByAMoveKeepsItsSource(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.syncFolder("f", "/Casa/Fotos")
	a, home := e.token(1, "a"), filepath.Join(e.root, "a")
	mkdirAll(t, filepath.Join(home, "Casa", "Fotos", "destino"))
	write(t, filepath.Join(home, "Casa", "Fotos", "destino", "y"), "y")
	pipe := filepath.Join(home, "Origem", "sub", "x")
	mkdirAll(t, filepath.Dir(pipe))
	if err := syscall.Mkfifo(pipe, 0o644); err != nil {
		t.Skip(err)
	}
	moved := make(chan int)
	go func() {
		moved <- api(a, "PATCH", move("/Origem", "/Casa/Fotos/destino")+"&override=true", "").Code
	}()
	// Once it is there, the copy is waiting for someone to write to the pipe.
	for i := 0; ; i++ {
		if _, err := os.Stat(filepath.Join(home, "Casa", "Fotos", "destino", "sub")); err == nil {
			break
		}
		if i == 500 {
			t.Fatal("the copy never started")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if rec := api(a, "PATCH", move("/Casa/Fotos", "/Casa/Album"), ""); rec.Code != 200 {
		t.Fatalf("move: %d %s", rec.Code, rec.Body)
	}
	w, err := os.OpenFile(pipe, os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	_ = w.Close()
	if code := <-moved; code != 503 {
		t.Errorf("want 503, got %d", code)
	}
	if _, err := os.Stat(pipe); err != nil {
		t.Errorf("the source is gone: %v", err)
	}
	if _, err := os.Stat(filepath.Join(home, "Casa", "Fotos")); err == nil {
		t.Error("the old folder came back")
	}
}
