package fbhttp

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"

	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func TestWritesThroughAShareLandAndAreNoticed(t *testing.T) {
	freshDirSizes(t)
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	a, b := e.token(1, "a"), e.token(2, "b")

	if rec := api(b, "POST", "/api/resources/Projetos/Minha%20Pasta/", ""); rec.Code != 200 {
		t.Fatalf("new folder: %d %s", rec.Code, rec.Body)
	}
	dir := filepath.Join(e.root, "a", "Projetos", "Minha Pasta")
	if fi, err := os.Stat(dir); err != nil || !fi.IsDir() {
		t.Fatalf("a new folder in a share must be a folder: %v %v", fi, err)
	}

	size := func() string { return api(a, "GET", "/api/size/Projetos/Minha%20Pasta", "").Body.String() }
	if !strings.Contains(size(), `"bytes":0`) {
		t.Fatal(size())
	}
	write(t, filepath.Join(e.root, "b", "x.txt"), "12345")
	// The web encodes the destination twice.
	if rec := api(b, "PATCH", "/api/resources/x.txt?action=copy&destination=%2FProjetos%2FMinha%2520Pasta%2Fx.txt", ""); rec.Code != 200 {
		t.Fatalf("copy: %d %s", rec.Code, rec.Body)
	}
	if !strings.Contains(size(), `"bytes":5`) {
		t.Fatalf("copied into the share, not noticed: %s", size())
	}
	if rec := api(b, "POST", "/api/resources/Projetos/Minha%20Pasta/y.txt", "123"); rec.Code != 200 {
		t.Fatalf("upload: %d %s", rec.Code, rec.Body)
	}
	if !strings.Contains(size(), `"bytes":8`) {
		t.Fatalf("written through the share, not noticed: %s", size())
	}
}

// fakeSyncthing keeps each folder's config, as patched.
type fakeSyncthing struct {
	noopEngine
	client  *http.Client
	url     string
	mu      sync.Mutex
	folders map[string]map[string]any
}

func (f *fakeSyncthing) Client() (*http.Client, string) { return f.client, f.url }

func newFakeSyncthing(t *testing.T) *fakeSyncthing {
	t.Helper()
	f := &fakeSyncthing{folders: map[string]map[string]any{}}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id, ok := strings.CutPrefix(r.URL.Path, "/rest/config/folders/")
		if !ok {
			return
		}
		f.mu.Lock()
		defer f.mu.Unlock()
		if f.folders[id] == nil {
			f.folders[id] = map[string]any{}
		}
		if r.Method == http.MethodPatch {
			cfg := f.folders[id]
			_ = json.NewDecoder(r.Body).Decode(&cfg)
		}
		_ = json.NewEncoder(w).Encode(f.folders[id])
	}))
	t.Cleanup(srv.Close)
	f.client, f.url = srv.Client(), srv.URL
	return f
}

// syncFolder records p (in user 1's files) as a synced folder on disk.
func (e *shareEnv) syncFolder(id, p string) *fbsync.SyncFolder {
	e.t.Helper()
	mkdirAll(e.t, filepath.Join(e.root, "a", p, ".stfolder"))
	f := &fbsync.SyncFolder{ID: id, STFolderID: "st-" + id, PathRelative: p}
	if err := e.st.Sync.ForUser(1).SaveFolder(f); err != nil {
		e.t.Fatal(err)
	}
	return f
}

func move(from, to string) string {
	return "/api/resources" + from + "?action=rename&destination=" + url.QueryEscape(url.PathEscape(to))
}

func TestSyncedFolderIsMovedAndItsOldAddressReserved(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.syncFolder("f", "/Casa/Fotos")
	mkdirAll(t, filepath.Join(e.root, "a", "Casa", "Fotos", "2024"))
	write(t, filepath.Join(e.root, "a", "Casa", "Fotos", "x.txt"), "x")
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Casa/Fotos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	a, b := e.token(1, "a"), e.token(2, "b")

	at := func(want string) {
		t.Helper()
		f, err := e.st.Sync.ForUser(1).GetFolder("f")
		if err != nil || f.PathRelative != want || f.MovingTo != "" {
			t.Fatalf("the folder is at %+v (%v), want %s", f, err, want)
		}
	}
	refused := func(token, dir string) {
		t.Helper()
		for _, c := range [][2]string{
			{"POST", "/api/resources" + dir + "/novo.txt"},
			{"PUT", "/api/resources" + dir + "/x.txt"},
			{"DELETE", "/api/resources" + dir + "/x.txt"},
			{"POST", "/api/resources" + dir + "/"},
			{"POST", "/api/resources" + dir + "/sub/"},
			{"POST", "/api/tus" + dir + "/novo.txt"},
			{"PATCH", "/api/tus" + dir + "/novo.txt"},
			{"GET", "/api/raw" + dir + "/x.txt"},
		} {
			rec := api(token, c[0], c[1], "oi")
			if rec.Code != 503 || !strings.Contains(rec.Body.String(), "(former synced path)") {
				t.Errorf("%s %s: %d %s, want 503", c[0], c[1], rec.Code, rec.Body)
			}
		}
		for _, action := range []string{"copy", "rename"} {
			rec := api(token, "PATCH", "/api/resources/solto.txt?action="+action+"&destination="+url.QueryEscape(dir+"/solto.txt"), "")
			if rec.Code != 503 {
				t.Errorf("%s into %s: %d %s", action, dir, rec.Code, rec.Body)
			}
		}
		if rec := api(token, "GET", "/api/resources"+dir, ""); rec.Code != 404 {
			t.Errorf("listing %s: %d", dir, rec.Code)
		}
	}
	write(t, filepath.Join(e.root, "a", "solto.txt"), "s")
	write(t, filepath.Join(e.root, "b", "solto.txt"), "s")

	// What is inside a synced folder moves as always, and reserves nothing.
	if rec := api(a, "PATCH", move("/Casa/Fotos/2024", "/Casa/Fotos/2025"), ""); rec.Code != 200 {
		t.Fatalf("inside: %d %s", rec.Code, rec.Body)
	}
	if rec := api(a, "POST", "/api/resources/Casa/Fotos/2024/", ""); rec.Code != 200 {
		t.Fatalf("inside, the old name: %d %s", rec.Code, rec.Body)
	}

	if rec := api(a, "PATCH", move("/Casa/Fotos", "/Album"), ""); rec.Code != 200 {
		t.Fatalf("rename: %d %s", rec.Code, rec.Body)
	}
	at("/Album")
	refused(a, "/Casa/Fotos")
	refused(b, "/Fotos")
	if _, err := os.Stat(filepath.Join(e.root, "b", "Fotos")); err == nil {
		t.Error("a guest's upload landed in their own files")
	}
	if rec := api(b, "POST", "/api/resources/Album/novo.txt", "oi"); rec.Code != 200 {
		t.Errorf("guest at the new name: %d %s", rec.Code, rec.Body)
	}
	// Nothing of this reaches a client.
	for _, q := range []string{"", "?include=shared"} {
		if rec := api(a, "GET", "/api/sync/folders"+q, ""); !strings.Contains(rec.Body.String(), `"/Album"`) || strings.Contains(rec.Body.String(), "ormer") {
			t.Errorf("folders: %s", rec.Body)
		}
	}
	if rec := api(a, "POST", "/api/sync/folders", `{"path":"/Casa/Fotos"}`); rec.Code != 503 {
		t.Errorf("syncing the old address: %d %s", rec.Code, rec.Body)
	}

	// Back to the old name, which then works, and the other is reserved.
	if rec := api(a, "PATCH", move("/Album", "/Casa/Fotos"), ""); rec.Code != 200 {
		t.Fatalf("back: %d %s", rec.Code, rec.Body)
	}
	at("/Casa/Fotos")
	refused(a, "/Album")
	refused(b, "/Album")
	for token, p := range map[string]string{a: "/Casa/Fotos/y.txt", b: "/Fotos/z.txt"} {
		if rec := api(token, "POST", "/api/resources"+p, "oi"); rec.Code != 200 {
			t.Errorf("%s: %d %s", p, rec.Code, rec.Body)
		}
	}

	// The folder around it: only the synced folder's own address is kept.
	if rec := api(a, "PATCH", move("/Casa", "/Lar"), ""); rec.Code != 200 {
		t.Fatalf("parent: %d %s", rec.Code, rec.Body)
	}
	at("/Lar/Fotos")
	if rec := api(a, "POST", "/api/resources/Casa/", ""); rec.Code != 200 {
		t.Errorf("the parent's old name is free: %d %s", rec.Code, rec.Body)
	}
	refused(a, "/Casa/Fotos")

	// No longer synced: nothing is reserved.
	if err := e.st.Sync.ForUser(1).DeleteFolder("f"); err != nil {
		t.Fatal(err)
	}
	for token, p := range map[string]string{a: "/Casa/Fotos/", b: "/Album/"} {
		if rec := api(token, "POST", "/api/resources"+p, ""); rec.Code != 200 {
			t.Errorf("%s after the sync was removed: %d %s", p, rec.Code, rec.Body)
		}
	}
}

func TestSyncedFolderMovesThatAreRefused(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.syncFolder("f", "/Fotos")
	e.syncFolder("g", "/Outra")
	mkdirAll(t, filepath.Join(e.root, "a", "Vazia"))
	mkdirAll(t, filepath.Join(e.root, "b", "Dele"))
	e.grant(&grants.Grant{OwnerUserID: 2, Path: "/Dele", IsDir: true, GranteeUserID: 1, Mode: grants.ModeWrite})
	if err := e.st.Users.Save(&users.User{Username: "adm", Password: "pw", Scope: "/",
		Perm: users.Permissions{Admin: true, Create: true, Modify: true, Delete: true, Rename: true}}); err != nil {
		t.Fatal(err)
	}
	a, adm := e.token(1, "a"), e.token(4, "adm")
	for name, c := range map[string][2]string{
		"into another synced folder": {a, move("/Fotos", "/Outra/Fotos")},
		"over what is there":         {a, move("/Fotos", "/Vazia") + "&override=true"},
		"into someone else's files":  {a, move("/Fotos", "/Dele/Fotos")},
		"another account's":          {adm, move("/a/Fotos", "/a/Album")},
	} {
		if rec := api(c[0], "PATCH", c[1], ""); rec.Code != 409 || !strings.Contains(rec.Body.String(), "(synced folder)") {
			t.Errorf("%s: %d %s, want 409", name, rec.Code, rec.Body)
		}
	}
	f, _ := e.st.Sync.ForUser(1).GetFolder("f")
	if f.PathRelative != "/Fotos" || len(f.FormerPaths) != 0 {
		t.Errorf("a refused move changed the record: %+v", f)
	}
	if _, err := os.Stat(filepath.Join(e.root, "a", "Fotos", ".stfolder")); err != nil {
		t.Error(err)
	}
	if rec := api(a, "PATCH", move("/Projetos/sub", "/Novo"), ""); rec.Code != 200 {
		t.Errorf("nothing synced there: %d %s", rec.Code, rec.Body)
	}
}

// A write that began before the move, and only then gets to its folder.
func TestUploadCaughtByAMoveIsToldToComeBack(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.syncFolder("f", "/Fotos")
	a := e.token(1, "a")
	svc := fbsync.NewService(e.st.Sync, e.st.Users, e.root, false, newFakeSyncthing(t))
	req, _ := http.NewRequest("POST", "/Fotos/x.txt", bodyFunc(func() {
		if rec := api(a, "PATCH", move("/Fotos", "/Album"), ""); rec.Code != 200 {
			t.Errorf("rename: %d %s", rec.Code, rec.Body)
		}
	}))
	req.Header.Set("X-Auth", a)
	rec := httptest.NewRecorder()
	handle(noticingSyncWrites(svc, resourcePostHandler(diskcache.NewNoOp(), svc)), "", e.st, e.server).ServeHTTP(rec, req)
	if rec.Code != 503 {
		t.Errorf("want 503, got %d %s", rec.Code, rec.Body)
	}
	if _, err := os.Stat(filepath.Join(e.root, "a", "Fotos")); err == nil {
		t.Error("the old folder came back")
	}
	noTemps(t, e.root)
}

// The piece being written goes along with the folder, still open.
func TestResumableUploadCaughtByAMoveLeavesNoTemp(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.syncFolder("f", "/Fotos")
	a := e.token(1, "a")
	svc := fbsync.NewService(e.st.Sync, e.st.Users, e.root, false, newFakeSyncthing(t))
	cache := newMemoryUploadCache()
	t.Cleanup(cache.Close)
	send := func(method string, h handleFunc, body io.Reader, header, value string) int {
		req, _ := http.NewRequest(method, "/Fotos/x.bin", body)
		req.Header.Set("X-Auth", a)
		req.Header.Set("Content-Type", "application/offset+octet-stream")
		req.Header.Set(header, value)
		rec := httptest.NewRecorder()
		handle(noticingSyncWrites(svc, h), "", e.st, e.server).ServeHTTP(rec, req)
		return rec.Code
	}
	if code := send("POST", tusPostHandler(cache, svc), nil, "Upload-Length", "10"); code != 201 {
		t.Fatalf("start: %d", code)
	}
	body := io.MultiReader(strings.NewReader("12345"), bodyFunc(func() {
		if rec := api(a, "PATCH", move("/Fotos", "/Album"), ""); rec.Code != 200 {
			t.Errorf("rename: %d %s", rec.Code, rec.Body)
		}
	}))
	if code := send("PATCH", tusPatchHandler(cache, svc), body, "Upload-Offset", "0"); code != 503 {
		t.Errorf("want 503, got %d", code)
	}
	noTemps(t, e.root)
}

func noTemps(t *testing.T, root string) {
	t.Helper()
	_ = filepath.Walk(root, func(p string, _ os.FileInfo, _ error) error {
		if strings.HasSuffix(p, ".fbupload.tmp") {
			t.Errorf("left behind: %s", p)
		}
		return nil
	})
}

// bodyFunc runs once while the body is read, then ends it.
type bodyFunc func()

func (f bodyFunc) Read([]byte) (int, error) { f(); return 0, io.EOF }
