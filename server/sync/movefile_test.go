package sync

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestMoveFileBetweenDisks(t *testing.T) {
	other, err := os.MkdirTemp("/dev/shm", "fbsync")
	if err != nil {
		t.Skip("no second filesystem here")
	}
	defer os.RemoveAll(other)
	src, dst := filepath.Join(other, "x.txt"), filepath.Join(t.TempDir(), "x~1.txt")
	when := time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC)
	if err := os.WriteFile(src, []byte("conteudo"), 0o640); err != nil {
		t.Fatal(err)
	}
	if err := os.Chtimes(src, when, when); err != nil {
		t.Fatal(err)
	}
	if os.Rename(src, dst) == nil {
		t.Skip("same filesystem")
	}
	if err := moveFile(src, dst); err != nil {
		t.Fatal(err)
	}
	info, err := os.Stat(dst)
	if err != nil || info.Mode().Perm() != 0o640 || !info.ModTime().Equal(when) {
		t.Fatalf("%v %v", info, err)
	}
	if b, _ := os.ReadFile(dst); string(b) != "conteudo" {
		t.Fatalf("%q", b)
	}
	if _, err := os.Stat(src); err == nil {
		t.Fatal("still at the source")
	}
	if left, _ := os.ReadDir(filepath.Dir(dst)); len(left) != 1 {
		t.Fatalf("left behind: %v", left)
	}
}
