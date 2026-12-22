package fbhttp

import (
	"math"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/quota"
)

func TestUploadsFinishAndGiveTheirSpaceBack(t *testing.T) {
	f := newTusTestFixture(t)
	u, err := f.st.Users.Get(f.scope, false, uint(1))
	if err != nil {
		t.Fatal(err)
	}
	u.HideDotfiles, u.QuotaBytes, u.Perm.Delete = true, 100, false
	if err := f.st.Users.Save(u); err != nil {
		t.Fatal(err)
	}
	quota.Invalidate(1)
	quota.ReleaseReservation(1, math.MaxInt64) // another test's unfinished upload
	base := f.srv.URL + "/api/tus/"
	send := func(method, name string, n int, body string, want int) {
		t.Helper()
		if res := f.do(t, method, base+name, "", n, strings.NewReader(body)); res.StatusCode != want {
			t.Fatalf("%s %s: %s, want %d", method, name, res.Status, want)
		}
	}

	// The client sends no PATCH for an empty file.
	send("POST", "vazio.txt", 0, "", http.StatusCreated)
	if fi, err := os.Stat(filepath.Join(f.scope, "vazio.txt")); err != nil || fi.Size() != 0 {
		t.Fatalf("empty file: %v", err)
	}

	// Hiding dotfiles is about what is listed, not about the temp file.
	send("POST", "a.txt", 60, "", http.StatusCreated)
	send("PATCH", "a.txt", 0, strings.Repeat("a", 60), http.StatusNoContent)

	// Refused ones keep nothing reserved: 40 are free throughout.
	for range 3 {
		send("POST", "a.txt", 40, "", http.StatusConflict)
	}
	// Cancelling needs no permission to delete files, and frees the space.
	send("POST", "b.txt", 40, "", http.StatusCreated)
	send("DELETE", "b.txt", 0, "", http.StatusNoContent)

	// Halfway, what arrived is not counted on top of what was reserved.
	send("POST", "c.txt", 30, "", http.StatusCreated)
	send("PATCH", "c.txt", 0, strings.Repeat("c", 20), http.StatusNoContent)
	quota.Invalidate(1)
	send("POST", "d.txt", 10, "", http.StatusCreated)
	send("POST", "e.txt", 1, "", http.StatusInsufficientStorage)
}

func TestSweepRemovesOnlyLeftoverUploads(t *testing.T) {
	root := t.TempDir()
	old := time.Now().Add(-time.Hour)
	put := func(name string, when time.Time) string {
		p := filepath.Join(root, "u", name)
		mkdirAll(t, filepath.Dir(p))
		write(t, p, "x")
		if err := os.Chtimes(p, when, when); err != nil {
			t.Fatal(err)
		}
		return p
	}
	gone := put(".syncthing.v.bin.fbupload.tmp", old)
	kept := []string{
		put(".syncthing.v.bin.tmp", old), // Syncthing's own
		put("v.fbupload.tmp", old),
		put(".syncthing.n.bin.fbupload.tmp", time.Now().Add(time.Hour)), // started meanwhile
	}
	SweepStaleUploads(root)
	if _, err := os.Stat(gone); err == nil {
		t.Error("leftover still there")
	}
	for _, p := range kept {
		if _, err := os.Stat(p); err != nil {
			t.Errorf("removed %s", p)
		}
	}
}
