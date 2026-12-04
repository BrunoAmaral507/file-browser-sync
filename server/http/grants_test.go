package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"

	"github.com/asdine/storm/v3"
	"github.com/gorilla/mux"

	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/groups"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

type shareEnv struct {
	t      *testing.T
	root   string
	st     *storage.Storage
	server *settings.Server
	key    []byte
}

// newShareEnv: users a(1), b(2), c(3) with their own folders under root;
// a owns /Projetos (x.txt, sub/y.txt) and /Docs (a.txt, b.txt).
func newShareEnv(t *testing.T) *shareEnv {
	t.Helper()
	root := t.TempDir()
	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatal(err)
	}
	key := []byte("test-signing-key")
	if err := st.Settings.Save(&settings.Settings{Key: key}); err != nil {
		t.Fatal(err)
	}
	all := users.Permissions{Create: true, Modify: true, Delete: true, Rename: true, Share: true, Download: true}
	for _, n := range []string{"a", "b", "c"} {
		if err := os.MkdirAll(filepath.Join(root, n), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := st.Users.Save(&users.User{Username: n, Password: "pw", Scope: "/" + n, Perm: all}); err != nil {
			t.Fatal(err)
		}
	}
	for rel, body := range map[string]string{
		"a/Projetos/x.txt":     "x",
		"a/Projetos/sub/y.txt": "y",
		"a/Docs/a.txt":         "a",
		"a/Docs/b.txt":         "b",
	} {
		p := filepath.Join(root, rel)
		_ = os.MkdirAll(filepath.Dir(p), 0o755)
		if err := os.WriteFile(p, []byte(body), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return &shareEnv{t: t, root: root, st: st, server: &settings.Server{Root: root}, key: key}
}

func (e *shareEnv) token(id uint, name string) string { return tokenFor(e.t, id, name, e.key) }

// shared calls /api/shared/{grant}/{kind}{rest} as the user with token.
func (e *shareEnv) shared(token, method, grant, kind, rest, body string, fn handleFunc) *httptest.ResponseRecorder {
	e.t.Helper()
	req, _ := http.NewRequest(method, "/api/shared/"+grant+"/"+kind+rest, strings.NewReader(body))
	req.Header.Set("X-Auth", token)
	req = mux.SetURLVars(req, map[string]string{"grant": grant})
	rec := httptest.NewRecorder()
	sharedRoute(kind, fn, e.st, e.server).ServeHTTP(rec, req)
	return rec
}

func (e *shareEnv) grant(g *grants.Grant) string {
	e.t.Helper()
	if err := e.st.Grants.Save(g); err != nil {
		e.t.Fatal(err)
	}
	return strconvU(g.ID)
}

func strconvU(id uint) string { return strconv.FormatUint(uint64(id), 10) }

func TestGrantReadOnlyListsButNeverWrites(t *testing.T) {
	e := newShareEnv(t)
	id := e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeRead})
	b, c := e.token(2, "b"), e.token(3, "c")
	nop := diskcache.NewNoOp()

	rec := e.shared(b, "GET", id, "resources", "/", "", resourceGetHandler)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"x.txt"`) {
		t.Fatalf("b lists the shared folder: %d %s", rec.Code, rec.Body)
	}
	if strings.Contains(rec.Body.String(), e.root) {
		t.Fatalf("the server's real path leaked: %s", rec.Body)
	}
	if rec := e.shared(b, "GET", id, "raw", "/sub/y.txt", "", rawHandler); rec.Body.String() != "y" {
		t.Fatalf("b downloads inside: %d %q", rec.Code, rec.Body)
	}
	for _, w := range []struct {
		method, path string
		fn           handleFunc
	}{
		{"POST", "/novo.txt", resourcePostHandler(nop, nil)},
		{"PUT", "/x.txt", resourcePutHandler(nil)},
		{"DELETE", "/x.txt", resourceDeleteHandler(nop, nil)},
		{"PATCH", "/x.txt?action=rename&destination=%2Fz.txt", resourcePatchHandler(nop, nil)},
	} {
		if rec := e.shared(b, w.method, id, "resources", w.path, "novo", w.fn); rec.Code != http.StatusForbidden {
			t.Fatalf("read-only %s: want 403, got %d", w.method, rec.Code)
		}
	}
	if _, err := os.Stat(filepath.Join(e.root, "a/Projetos/x.txt")); err != nil {
		t.Fatal("x.txt must still be there")
	}
	// Someone it was not shared with: as if it did not exist.
	if rec := e.shared(c, "GET", id, "resources", "/", "", resourceGetHandler); rec.Code != http.StatusNotFound {
		t.Fatalf("c: want 404, got %d", rec.Code)
	}
	// Out of the shared folder: not reachable.
	if rec := e.shared(b, "GET", id, "raw", "/../Docs/a.txt", "", rawHandler); rec.Code == http.StatusOK && rec.Body.String() == "a" {
		t.Fatal("escaped the shared folder")
	}
}

func TestGrantWriteThroughGroupLandsInOwnersFolder(t *testing.T) {
	e := newShareEnv(t)
	g := &groups.Group{OwnerUserID: 1, Name: "Amigos", Members: []uint{2, 3}}
	if err := e.st.Groups.Save(g); err != nil {
		t.Fatal(err)
	}
	id := e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeGroupID: g.ID, Mode: grants.ModeWrite})
	c := e.token(3, "c")
	nop := diskcache.NewNoOp()

	if rec := e.shared(c, "POST", id, "resources", "/sub/novo.txt?override=true", "do c", resourcePostHandler(nop, nil)); rec.Code != http.StatusOK {
		t.Fatalf("c writes: %d %s", rec.Code, rec.Body)
	}
	got, err := os.ReadFile(filepath.Join(e.root, "a/Projetos/sub/novo.txt"))
	if err != nil || string(got) != "do c" {
		t.Fatalf("the file must land in a's folder: %v %q", err, got)
	}
	if _, err := os.Stat(filepath.Join(e.root, "c/sub/novo.txt")); err == nil {
		t.Fatal("must not land in c's own folder")
	}
	// The shared folder itself cannot be renamed or deleted from inside.
	if rec := e.shared(c, "DELETE", id, "resources", "/", "", resourceDeleteHandler(nop, nil)); rec.Code != http.StatusForbidden {
		t.Fatalf("delete root: want 403, got %d", rec.Code)
	}
	// Leaving the group ends the access at once.
	g.Members = []uint{2}
	if err := e.st.Groups.Save(g); err != nil {
		t.Fatal(err)
	}
	if rec := e.shared(c, "GET", id, "resources", "/", "", resourceGetHandler); rec.Code != http.StatusNotFound {
		t.Fatalf("after leaving: want 404, got %d", rec.Code)
	}
}

func TestGrantOnASingleFileHidesItsNeighbours(t *testing.T) {
	e := newShareEnv(t)
	id := e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Docs/a.txt", GranteeUserID: 2, Mode: grants.ModeWrite})
	b := e.token(2, "b")
	rec := e.shared(b, "GET", id, "resources", "/", "", resourceGetHandler)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"a.txt"`) || strings.Contains(rec.Body.String(), `"b.txt"`) {
		t.Fatalf("only a.txt visible: %d %s", rec.Code, rec.Body)
	}
	if rec := e.shared(b, "GET", id, "raw", "/b.txt", "", rawHandler); rec.Code == http.StatusOK {
		t.Fatal("b.txt must not be reachable")
	}
	if rec := e.shared(b, "PUT", id, "resources", "/a.txt", "novo", resourcePutHandler(nil)); rec.Code != http.StatusOK {
		t.Fatalf("editing the shared file: %d %s", rec.Code, rec.Body)
	}
	if rec := e.shared(b, "POST", id, "resources", "/c.txt", "x", resourcePostHandler(diskcache.NewNoOp(), nil)); rec.Code != http.StatusForbidden {
		t.Fatalf("no new files next to a shared file: want 403, got %d", rec.Code)
	}
}

func TestOwnerRenameMovesTheGrantAndDeleteDropsIt(t *testing.T) {
	e := newShareEnv(t)
	id := e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos/sub", IsDir: true, GranteeUserID: 2, Mode: grants.ModeRead})
	a := e.token(1, "a")
	nop := diskcache.NewNoOp()
	call := func(method, url string, fn handleFunc) int {
		req, _ := http.NewRequest(method, url, nil)
		req.Header.Set("X-Auth", a)
		rec := httptest.NewRecorder()
		handle(fn, "", e.st, e.server).ServeHTTP(rec, req)
		return rec.Code
	}
	if code := call("PATCH", "/Projetos?action=rename&destination=%2FArquivo", resourcePatchHandler(nop, nil)); code != http.StatusOK {
		t.Fatalf("rename: %d", code)
	}
	g, _ := e.st.Grants.Get(1)
	if g.Path != "/Arquivo/sub" {
		t.Fatalf("grant must follow the rename, got %s", g.Path)
	}
	if rec := e.shared(e.token(2, "b"), "GET", id, "raw", "/y.txt", "", rawHandler); rec.Body.String() != "y" {
		t.Fatalf("still reachable after the rename: %d", rec.Code)
	}
	if code := call("DELETE", "/Arquivo", resourceDeleteHandler(nop, nil)); code != http.StatusNoContent && code != http.StatusOK {
		t.Fatalf("delete: %d", code)
	}
	if _, err := e.st.Grants.Get(1); err == nil {
		t.Fatal("the grant must go with the deleted folder")
	}
}

func TestSharedListShowsWhatOthersShared(t *testing.T) {
	e := newShareEnv(t)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	req, _ := http.NewRequest("GET", "/", nil)
	req.Header.Set("X-Auth", e.token(2, "b"))
	rec := httptest.NewRecorder()
	handle(sharedListHandler, "", e.st, e.server).ServeHTTP(rec, req)
	body := rec.Body.String()
	if !strings.Contains(body, `"name":"Projetos"`) || !strings.Contains(body, `"username":"a"`) ||
		strings.Contains(body, "/Projetos") {
		t.Fatalf("want name and owner, never the path: %s", body)
	}
}

// Through the real router: the public links' PathPrefix("/share") once
// caught /api/shared and answered with an empty list.
func TestSharedRoutesReachTheirHandlers(t *testing.T) {
	e := newShareEnv(t)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeRead})
	h, err := NewHandler(nil, diskcache.NewNoOp(), nil, e.st, e.server, fstest.MapFS{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	b := e.token(2, "b")
	get := func(url string) string {
		req, _ := http.NewRequest("GET", url, nil)
		req.Header.Set("X-Auth", b)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec.Body.String()
	}
	if body := get("/api/shared"); !strings.Contains(body, `"name":"Projetos"`) {
		t.Fatalf("GET /api/shared: %s", body)
	}
	if body := get("/api/shared/1"); !strings.Contains(body, `"mode":"read"`) {
		t.Fatalf("GET /api/shared/1: %s", body)
	}
	if body := get("/api/shared/1/resources/"); !strings.Contains(body, `"x.txt"`) {
		t.Fatalf("GET /api/shared/1/resources/: %s", body)
	}
	if body := get("/api/shared/1/raw/sub/y.txt"); body != "y" {
		t.Fatalf("GET /api/shared/1/raw/sub/y.txt: %q", body)
	}
}

// Shared items show in the person's own files ("mounts", ownCloud style).
func TestMountsShowSharedItemsAsTheirOwn(t *testing.T) {
	e := newShareEnv(t)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Docs/a.txt", GranteeUserID: 2, Mode: grants.ModeRead})
	// b already has something called "Docs" — irrelevant — and a file to move.
	_ = os.WriteFile(filepath.Join(e.root, "b", "meu.txt"), []byte("de b"), 0o644)
	h, err := NewHandler(nil, diskcache.NewNoOp(), nil, e.st, e.server, fstest.MapFS{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	b := e.token(2, "b")
	do := func(method, url, body string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(method, url, strings.NewReader(body))
		req.Header.Set("X-Auth", b)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec
	}

	root := do("GET", "/api/resources/", "").Body.String()
	if !strings.Contains(root, `"name":"Projetos"`) || !strings.Contains(root, `"name":"a.txt"`) ||
		!strings.Contains(root, `"shared":{"owner":"a","mode":"write","grantId":1}`) || strings.Contains(root, e.root) ||
		!strings.Contains(root, `"type":"text"`) {
		t.Fatalf("root must list the mounts, marked, never the real path: %s", root)
	}
	inside := do("GET", "/api/resources/Projetos/", "").Body.String()
	if !strings.Contains(inside, `"path":"/Projetos/x.txt"`) {
		t.Fatalf("paths inside a mount are the person's own: %s", inside)
	}
	if body := do("GET", "/api/raw/Projetos/sub/y.txt", "").Body.String(); body != "y" {
		t.Fatalf("raw through the mount: %q", body)
	}
	if body := do("GET", "/api/raw/a.txt", "").Body.String(); body != "a" {
		t.Fatalf("a single shared file at the root: %q", body)
	}
	if rec := do("PUT", "/api/resources/a.txt", "x"); rec.Code != http.StatusForbidden {
		t.Fatalf("read-only file: want 403, got %d", rec.Code)
	}
	// Writing inside the write share lands in a's folder.
	if rec := do("POST", "/api/resources/Projetos/novo.txt?override=true", "novo"); rec.Code != http.StatusOK {
		t.Fatalf("write through the mount: %d %s", rec.Code, rec.Body)
	}
	if _, err := os.Stat(filepath.Join(e.root, "a/Projetos/novo.txt")); err != nil {
		t.Fatal("must land in a's folder")
	}
	if _, err := os.Stat(filepath.Join(e.root, "b/Projetos")); err == nil {
		t.Fatal("no real Projetos folder may appear in b's files")
	}
	// Moving my own file into the shared folder, and copying one back out.
	if rec := do("PATCH", "/api/resources/meu.txt?action=rename&destination=%2FProjetos%2Fmeu.txt", ""); rec.Code != http.StatusOK {
		t.Fatalf("move into the share: %d %s", rec.Code, rec.Body)
	}
	if got, _ := os.ReadFile(filepath.Join(e.root, "a/Projetos/meu.txt")); string(got) != "de b" {
		t.Fatal("the moved file must be in a's folder")
	}
	if _, err := os.Stat(filepath.Join(e.root, "b/meu.txt")); err == nil {
		t.Fatal("and gone from b's")
	}
	if rec := do("PATCH", "/api/resources/Projetos/x.txt?action=copy&destination=%2Fcopia.txt", ""); rec.Code != http.StatusOK {
		t.Fatalf("copy out of the share: %d %s", rec.Code, rec.Body)
	}
	if got, _ := os.ReadFile(filepath.Join(e.root, "b/copia.txt")); string(got) != "x" {
		t.Fatal("the copy must be in b's own folder")
	}
	// Inside the same share: a normal rename.
	if rec := do("PATCH", "/api/resources/Projetos/x.txt?action=rename&destination=%2FProjetos%2Fsub%2Fx.txt", ""); rec.Code != http.StatusOK {
		t.Fatalf("rename inside the share: %d %s", rec.Code, rec.Body)
	}
	if _, err := os.Stat(filepath.Join(e.root, "a/Projetos/sub/x.txt")); err != nil {
		t.Fatal("renamed inside a's folder")
	}
	// The mount itself: not renamed, not deleted.
	if rec := do("PATCH", "/api/resources/Projetos?action=rename&destination=%2FOutro", ""); rec.Code != http.StatusForbidden {
		t.Fatalf("renaming the mount: want 403, got %d", rec.Code)
	}
	if rec := do("DELETE", "/api/resources/Projetos", ""); rec.Code != http.StatusForbidden {
		t.Fatalf("deleting the mount: want 403, got %d", rec.Code)
	}

	// A real folder of b's with the same name wins; the mount is renamed.
	_ = os.MkdirAll(filepath.Join(e.root, "b", "Projetos"), 0o755)
	root = do("GET", "/api/resources/", "").Body.String()
	if !strings.Contains(root, `"name":"Projetos (de a)"`) {
		t.Fatalf("collision: want \"Projetos (de a)\": %s", root)
	}
	if body := do("GET", "/api/raw/Projetos%20(de%20a)/novo.txt", "").Body.String(); body != "novo" {
		t.Fatalf("renamed mount still reaches the share: %q", body)
	}
}

// The person it was shared with can take a direct share out of their files;
// one that came through a group goes by leaving the group.
func TestRecipientLeavesADirectShareNotAGroupOne(t *testing.T) {
	e := newShareEnv(t)
	direct := e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	g := &groups.Group{OwnerUserID: 1, Name: "Amigos", Members: []uint{2}}
	if err := e.st.Groups.Save(g); err != nil {
		t.Fatal(err)
	}
	viaGroup := e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Docs", IsDir: true, GranteeGroupID: g.ID, Mode: grants.ModeRead})
	h, err := NewHandler(nil, diskcache.NewNoOp(), nil, e.st, e.server, fstest.MapFS{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	do := func(token, method, url string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(method, url, nil)
		req.Header.Set("X-Auth", token)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec
	}
	b, c := e.token(2, "b"), e.token(3, "c")
	if root := do(b, "GET", "/api/resources/").Body.String(); !strings.Contains(root, `"group":"Amigos"`) {
		t.Fatalf("a share through a group names the group: %s", root)
	}
	if rec := do(c, "DELETE", "/api/shared/"+direct); rec.Code != http.StatusNotFound {
		t.Fatalf("someone else's share: want 404, got %d", rec.Code)
	}
	if rec := do(b, "DELETE", "/api/shared/"+viaGroup); rec.Code != http.StatusConflict {
		t.Fatalf("through a group: want 409, got %d", rec.Code)
	}
	if rec := do(b, "DELETE", "/api/shared/"+direct); rec.Code != http.StatusNoContent {
		t.Fatalf("leave: want 204, got %d %s", rec.Code, rec.Body)
	}
	root := do(b, "GET", "/api/resources/").Body.String()
	if strings.Contains(root, `"name":"Projetos"`) || !strings.Contains(root, `"name":"Docs"`) {
		t.Fatalf("Projetos must be gone, Docs stays: %s", root)
	}
	if _, err := os.Stat(filepath.Join(e.root, "a/Projetos/x.txt")); err != nil {
		t.Fatal("leaving never touches the owner's files")
	}
}

// Searching all of one's files also finds what others shared (the mounts),
// with the same limits: a single shared file never exposes its neighbours.
func TestSearchFromTheRootIncludesMounts(t *testing.T) {
	e := newShareEnv(t)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeRead})
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Docs/a.txt", GranteeUserID: 2, Mode: grants.ModeRead})
	_ = os.WriteFile(filepath.Join(e.root, "b", "y-meu.txt"), []byte("b"), 0o644)
	h, err := NewHandler(nil, diskcache.NewNoOp(), nil, e.st, e.server, fstest.MapFS{}, nil)
	if err != nil {
		t.Fatal(err)
	}
	search := func(url string) string {
		req, _ := http.NewRequest("GET", url, nil)
		req.Header.Set("X-Auth", e.token(2, "b"))
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec.Body.String()
	}
	body := search("/api/search/?query=y")
	if !strings.Contains(body, `"path":"y-meu.txt"`) || !strings.Contains(body, `"owner":"a","path":"Projetos/sub/y.txt"`) {
		t.Fatalf("own files and the shared folder: %s", body)
	}
	body = search("/api/search/?query=.txt")
	if !strings.Contains(body, `"path":"a.txt"`) || strings.Contains(body, "b.txt") {
		t.Fatalf("the shared file, never its neighbour: %s", body)
	}
	// Inside the mount, paths stay relative to it.
	if body := search("/api/search/Projetos/?query=y"); !strings.Contains(body, `"path":"sub/y.txt"`) || strings.Contains(body, "y-meu") {
		t.Fatalf("inside the mount: %s", body)
	}
}
