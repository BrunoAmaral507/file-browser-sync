package fbhttp

import (
	"archive/zip"
	"bytes"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"testing/fstest"
	"time"

	fbAuth "github.com/brunoamaral507/file-browser-sync/server/auth"
	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/rules"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func apiOf(t *testing.T, e *shareEnv) func(token, method, url, body string) *httptest.ResponseRecorder {
	t.Helper()
	svc := fbsync.NewService(e.st.Sync, e.st.Users, e.root, false, newFakeSyncthing(t))
	svc.SetShareMover(e.st.Grants.MoveSynced)
	h, err := NewHandler(nil, diskcache.NewNoOp(), nil, e.st, e.server, fstest.MapFS{}, svc)
	if err != nil {
		t.Fatal(err)
	}
	return func(token, method, url, body string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(method, url, strings.NewReader(body))
		if token != "" {
			req.Header.Set("X-Auth", token)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec
	}
}

// Deleted files and old versions left in a zip, and a guest who may edit
// could delete the owner's versions for good.
func TestOldVersionsAreNotFilesOfAShare(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	versions := filepath.Join(e.root, "a", "Projetos", "sub", ".stversions")
	mkdirAll(t, versions)
	write(t, filepath.Join(versions, "apagado~20260101-000000.txt"), "segredo")
	b := e.token(2, "b")

	for _, p := range []string{"/api/resources/Projetos/sub/.stversions", "/api/resources/Projetos/sub/.stversions/apagado~20260101-000000.txt"} {
		if code := api(b, "DELETE", p, "").Code; code < 400 {
			t.Errorf("DELETE %s: %d", p, code)
		}
	}
	if code := api(b, "GET", "/api/raw/Projetos/sub/.stversions/apagado~20260101-000000.txt", "").Code; code < 400 {
		t.Errorf("reading an old version as a file: %d", code)
	}
	if _, err := os.Stat(filepath.Join(versions, "apagado~20260101-000000.txt")); err != nil {
		t.Error("the owner's version is gone")
	}
	body := api(b, "GET", "/api/raw/Projetos?algo=zip", "").Body.Bytes()
	z, err := zip.NewReader(bytes.NewReader(body), int64(len(body)))
	if err != nil {
		t.Fatal(err)
	}
	if len(z.File) == 0 {
		t.Fatal("empty zip")
	}
	for _, f := range z.File {
		if strings.Contains(f.Name, ".stversions") {
			t.Errorf("in the zip: %s", f.Name)
		}
	}
	// A copy starts with no versions; the original keeps its own.
	if code := api(b, "PATCH", "/api/resources/Projetos/sub?action=copy&destination=%2Fcopia", "").Code; code != http.StatusOK {
		t.Fatalf("copy: %d", code)
	}
	if _, err := os.Stat(filepath.Join(e.root, "b", "copia", "y.txt")); err != nil {
		t.Error("the copy has no files")
	}
	if _, err := os.Stat(filepath.Join(e.root, "b", "copia", ".stversions")); err == nil {
		t.Error("the owner's versions were copied to the guest")
	}
	// Moved out: they stay the owner's, in their Lixeira.
	if code := api(b, "PATCH", "/api/resources/Projetos/sub?action=rename&destination=%2Fmovida", "").Code; code != http.StatusOK {
		t.Fatalf("move: %d", code)
	}
	if got, err := os.ReadFile(filepath.Join(e.root, "a", ".stversions", "Projetos", "sub", "apagado~20260101-000000.txt")); err != nil || string(got) != "segredo" {
		t.Errorf("moving the folder out lost the owner's version: %v", err)
	}
}

// Syncing reads, writes and deletes: it takes the same permissions and
// rules as doing it by hand.
func TestSyncingObeysPermissionsAndRules(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	u, err := e.st.Users.Get(e.root, false, uint(3))
	if err != nil {
		t.Fatal(err)
	}
	mkdirAll(t, filepath.Join(e.root, "c", "Fotos", "Privado"))
	write(t, filepath.Join(e.root, "c", "Fotos", "x.txt"), "x")
	c := e.token(3, "c")
	create := func(path, mode string) int {
		return api(c, "POST", "/api/sync/folders", `{"label":"x","path":"`+path+`","mode":"`+mode+`"}`).Code
	}

	u.Rules = []rules.Rule{{Path: "/Fotos/Privado", Allow: false}}
	if err := e.st.Users.Update(u, "Rules"); err != nil {
		t.Fatal(err)
	}
	for _, p := range []string{"/Fotos", "/Fotos/Privado"} {
		if code := create(p, "bidirecional"); code != http.StatusForbidden {
			t.Errorf("syncing %s, which a rule hides: %d", p, code)
		}
	}
	u.Rules, u.Perm.Delete = nil, false
	if err := e.st.Users.Update(u, "Rules", "Perm"); err != nil {
		t.Fatal(err)
	}
	if code := create("/Fotos", "bidirecional"); code != http.StatusForbidden {
		t.Errorf("two-way sync without the delete permission: %d", code)
	}
	if err := e.st.Sync.ForUser(3).SaveFolder(&fbsync.SyncFolder{ID: "f", OwnerUserID: 3, STFolderID: "f-st",
		PathRelative: "/Fotos", Mode: fbsync.ModeSendOnly}); err != nil {
		t.Fatal(err)
	}
	if code := api(c, "DELETE", "/api/sync/folders/f?apagarArquivos=true", "").Code; code != http.StatusForbidden {
		t.Errorf("deleting the files without the delete permission: %d", code)
	}
	if _, err := os.Stat(filepath.Join(e.root, "c", "Fotos", "x.txt")); err != nil {
		t.Error("the files are gone")
	}
}

func TestLoginLimitCannotBeDodged(t *testing.T) {
	loginAttempts = &loginAttemptTracker{byKey: make(map[string]*loginAttemptState)}
	st, server := jsonAuthStorage(t, map[string]string{"alice": "certa", "eve": "dela"})
	route := handle(loginRateLimited(loginHandler(DefaultTokenExpirationTime)), "", st, server)
	try := func(ip, body string) int {
		req, _ := http.NewRequest(http.MethodPost, "/login", strings.NewReader(body))
		req.RemoteAddr = ip + ":1"
		rec := httptest.NewRecorder()
		route.ServeHTTP(rec, req)
		return rec.Code
	}
	// Anything after the JSON hid the username from its bucket.
	for i := range loginRateLimitMaxAttempts + 1 {
		try("198.51.100."+string(rune('1'+i)), `{"username":"alice","password":"x"} lixo`)
	}
	if code := try("198.51.100.99", `{"username":"alice","password":"x"}`); code != http.StatusTooManyRequests {
		t.Errorf("trailing garbage dodged the username limit: %d", code)
	}

	// Signing in to one's own account must not wipe the address's failures.
	loginAttempts = &loginAttemptTracker{byKey: make(map[string]*loginAttemptState)}
	refused := false
	for range 4 * loginRateLimitMaxAttempts {
		refused = refused || try("203.0.113.5", `{"username":"alice`+time.Now().String()+`","password":"x"}`) == http.StatusTooManyRequests
		try("203.0.113.5", `{"username":"eve","password":"dela"}`)
	}
	if !refused {
		t.Error("own logins kept resetting the address's limit")
	}

	// All at once: they must not all get in before the first one fails.
	loginAttempts = &loginAttemptTracker{byKey: make(map[string]*loginAttemptState)}
	var wg sync.WaitGroup
	var mu sync.Mutex
	checked := 0
	for range 40 {
		wg.Go(func() {
			if try("203.0.113.6", `{"username":"alice","password":"x"}`) == http.StatusForbidden {
				mu.Lock()
				checked++
				mu.Unlock()
			}
		})
	}
	wg.Wait()
	if checked > loginRateLimitMaxAttempts+1 {
		t.Errorf("%d guesses at once were all checked", checked)
	}

	// Ordinary use is never counted.
	loginAttempts = &loginAttemptTracker{byKey: make(map[string]*loginAttemptState)}
	for i := range 3 * loginRateLimitMaxAttempts {
		if code := try("203.0.113.7", `{"username":"eve","password":"dela"}`); code != http.StatusOK {
			t.Fatalf("login %d with the right password: %d", i, code)
		}
	}
}

func TestChangingThePasswordEndsOtherSessions(t *testing.T) {
	e := newShareEnv(t)
	s, _ := e.st.Settings.Get()
	s.AuthMethod, s.MinimumPasswordLength = fbAuth.MethodJSONAuth, 1
	if err := e.st.Settings.Save(s); err != nil {
		t.Fatal(err)
	}
	hash, _ := users.HashPwd("antiga")
	u, _ := e.st.Users.Get(e.root, false, uint(1))
	u.Password = hash
	if err := e.st.Users.Save(u); err != nil {
		t.Fatal(err)
	}
	api := apiOf(t, e)
	other := e.token(1, "a")
	if code := api(other, "GET", "/api/resources/", "").Code; code != http.StatusOK {
		t.Fatalf("before: %d", code)
	}
	time.Sleep(1100 * time.Millisecond) // the token's clock counts seconds
	rec := api(other, "PUT", "/api/users/1",
		`{"what":"user","which":["password"],"current_password":"antiga","data":{"id":1,"password":"Trocada-9187"}}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("changing it: %d %s", rec.Code, rec.Body)
	}
	if code := api(other, "GET", "/api/resources/", "").Code; code != http.StatusUnauthorized {
		t.Errorf("an old session survived the new password: %d", code)
	}
	cookies := rec.Result().Cookies()
	if len(cookies) != 1 {
		t.Fatal("no new session for who changed it")
	}
	if code := api(cookies[0].Value, "GET", "/api/resources/", "").Code; code != http.StatusOK {
		t.Errorf("who changed it was signed out: %d", code)
	}
}
