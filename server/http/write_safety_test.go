package fbhttp

import (
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"testing/fstest"

	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/rules"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

// droppedBody is a connection lost after a few bytes.
type droppedBody struct{ r io.Reader }

func (b droppedBody) Read(p []byte) (int, error) {
	n, err := b.r.Read(p)
	if err == io.EOF {
		err = errors.New("connection reset")
	}
	return n, err
}

// A write cut halfway used to delete the original (POST) or leave half of it
// (PUT); a file sent with a folder's name deleted the whole folder.
func TestWritesNeverLoseWhatIsThere(t *testing.T) {
	scope, st, svc, signed := archiveTestFixture(t, 5)
	do := func(method, url string, body io.Reader, fn handleFunc) int {
		req, _ := http.NewRequest(method, url, body)
		req.Header.Set("X-Auth", signed)
		rec := httptest.NewRecorder()
		handle(fn, "", st, &settings.Server{}).ServeHTTP(rec, req)
		return rec.Code
	}
	post, put := resourcePostHandler(diskcache.NewNoOp(), svc), resourcePutHandler(svc)
	for _, dir := range []string{"fotos", "solta"} { // synced and not
		mkdirAll(t, filepath.Join(scope, dir, "Album"))
		write(t, filepath.Join(scope, dir, "Album", "x.txt"), "x")
		f := filepath.Join(scope, dir, "nota.txt")
		write(t, f, "original")
		for method, fn := range map[string]handleFunc{"POST": post, "PUT": put} {
			if code := do(method, "/"+dir+"/nota.txt?override=true", droppedBody{strings.NewReader("no")}, fn); code < 400 {
				t.Errorf("%s %s: a cut write answered %d", dir, method, code)
			}
			if got, _ := os.ReadFile(f); string(got) != "original" {
				t.Errorf("%s %s: the original is now %q", dir, method, got)
			}
			if code := do(method, "/"+dir+"/Album?override=true", strings.NewReader("no"), fn); code != http.StatusConflict {
				t.Errorf("%s %s over a folder: want 409, got %d", dir, method, code)
			}
			if _, err := os.Stat(filepath.Join(scope, dir, "Album", "x.txt")); err != nil {
				t.Errorf("%s %s: the folder is gone", dir, method)
			}
		}
		if left, _ := filepath.Glob(filepath.Join(scope, dir, ".syncthing.*")); len(left) != 0 {
			t.Errorf("temp files left: %v", left)
		}
	}
	if found, _ := versionFileIn(t, filepath.Join(scope, "fotos"), "nota"); found {
		t.Error("nothing was replaced, so nothing is an old version")
	}
	// A move whose source is gone leaves the destination where it was.
	if code := do("PATCH", "/fotos/sumiu.txt?action=rename&override=true&destination=%2Ffotos%2Fnota.txt", nil,
		resourcePatchHandler(diskcache.NewNoOp(), svc)); code != http.StatusNotFound {
		t.Errorf("move of a missing file: %d", code)
	}
	if got, _ := os.ReadFile(filepath.Join(scope, "fotos", "nota.txt")); string(got) != "original" {
		t.Errorf("a refused move took the destination away: %q", got)
	}
}

func TestCopyBetweenMineAndAShareKeepsVersionsAndRules(t *testing.T) {
	e := newShareEnv(t)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	svc := fbsync.NewService(e.st.Sync, e.st.Users, e.root, false, nil)
	if err := e.st.Sync.ForUser(1).SaveFolder(&fbsync.SyncFolder{ID: "f", OwnerUserID: 1, STFolderID: "f-st",
		PathRelative: "/Projetos", Mode: fbsync.ModeBidirectional, Paused: true}); err != nil {
		t.Fatal(err)
	}
	h, err := NewHandler(nil, diskcache.NewNoOp(), nil, e.st, e.server, fstest.MapFS{}, svc)
	if err != nil {
		t.Fatal(err)
	}
	b := e.token(2, "b")
	patch := func(url string) int {
		req, _ := http.NewRequest("PATCH", url, http.NoBody)
		req.Header.Set("X-Auth", b)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec.Code
	}
	mkdirAll(t, filepath.Join(e.root, "b", "sub"))
	write(t, filepath.Join(e.root, "b", "sub", "y.txt"), "de b")
	if code := patch("/api/resources/sub?action=copy&override=true&destination=%2FProjetos%2Fsub"); code != http.StatusOK {
		t.Fatalf("merge into the share: %d", code)
	}
	if found, content := versionOfIn(t, filepath.Join(e.root, "a", "Projetos"), "sub/y.txt"); !found || content != "y" {
		t.Errorf("the owner's file was replaced with no version kept (%v %q)", found, content)
	}

	a, err := e.st.Users.Get(e.root, false, uint(1))
	if err != nil {
		t.Fatal(err)
	}
	a.Rules = []rules.Rule{{Path: "/Projetos/sub/y.txt"}}
	if err := e.st.Users.Update(a, "Rules"); err != nil {
		t.Fatal(err)
	}
	if code := patch("/api/resources/Projetos/sub?action=copy&destination=%2Fcopia"); code != http.StatusForbidden {
		t.Errorf("copying a folder with a denied file out of the share: want 403, got %d", code)
	}
}
