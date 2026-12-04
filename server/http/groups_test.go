package fbhttp

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/asdine/storm/v3"
	"github.com/golang-jwt/jwt/v5"
	"github.com/gorilla/mux"

	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// multiUserStorage: one user per name (IDs 1, 2, …), all allowed to share.
func multiUserStorage(t *testing.T, key []byte, names ...string) *storage.Storage {
	t.Helper()
	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatal(err)
	}
	for _, n := range names {
		u := &users.User{Username: n, Password: "pw", Perm: users.Permissions{Share: true, Download: true, CreateGroups: true}}
		if err := st.Users.Save(u); err != nil {
			t.Fatal(err)
		}
	}
	if err := st.Settings.Save(&settings.Settings{Key: key}); err != nil {
		t.Fatal(err)
	}
	return st
}

func tokenFor(t *testing.T, id uint, name string, key []byte) string {
	t.Helper()
	claims := &authToken{
		User: userInfo{ID: id, Username: name},
		RegisteredClaims: jwt.RegisteredClaims{
			IssuedAt:  jwt.NewNumericDate(time.Now().Add(-time.Minute)),
			ExpiresAt: jwt.NewNumericDate(time.Now().Add(time.Hour)),
		},
	}
	signed, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString(key)
	if err != nil {
		t.Fatal(err)
	}
	return signed
}

func call(t *testing.T, st *storage.Storage, fn handleFunc, method, url, token, body string, vars map[string]string) *httptest.ResponseRecorder {
	t.Helper()
	req, _ := http.NewRequest(method, url, strings.NewReader(body))
	req.Header.Set("X-Auth", token)
	if vars != nil {
		req = mux.SetURLVars(req, vars)
	}
	rec := httptest.NewRecorder()
	handle(fn, "", st, &settings.Server{}).ServeHTTP(rec, req)
	return rec
}

func TestGroupsCreatedByUsersAndSeenByMembers(t *testing.T) {
	key := []byte("test-signing-key")
	st := multiUserStorage(t, key, "a", "b", "c", "d")
	a, b, d := tokenFor(t, 1, "a", key), tokenFor(t, 2, "b", key), tokenFor(t, 4, "d", key)

	rec := call(t, st, groupCreateHandler, "POST", "/", a, `{"name":"Amigos","members":[2,3]}`, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("create: %d %s", rec.Code, rec.Body)
	}
	var g groupResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &g)
	if g.Role != "owner" || len(g.Members) != 2 || g.Members[0].Username != "b" {
		t.Fatalf("unexpected group %+v", g)
	}
	id := map[string]string{"id": "1"}

	// A member sees it, as member, and cannot change it.
	rec = call(t, st, groupsListHandler, "GET", "/", b, "", nil)
	if !strings.Contains(rec.Body.String(), `"role":"member"`) {
		t.Fatalf("b should see Amigos as member: %s", rec.Body)
	}
	if rec = call(t, st, groupUpdateHandler, "PUT", "/", b, `{"name":"X","members":[]}`, id); rec.Code != http.StatusForbidden {
		t.Fatalf("member editing: want 403, got %d", rec.Code)
	}
	// Someone outside does not even see it.
	if rec = call(t, st, groupGetHandler, "GET", "/", d, "", id); rec.Code != http.StatusNotFound {
		t.Fatalf("outsider: want 404, got %d", rec.Code)
	}
	// Unknown member IDs are refused.
	if rec = call(t, st, groupUpdateHandler, "PUT", "/", a, `{"name":"Amigos","members":[99]}`, id); rec.Code != http.StatusBadRequest {
		t.Fatalf("unknown member: want 400, got %d", rec.Code)
	}
	// Same name twice for the same owner: 409.
	if rec = call(t, st, groupCreateHandler, "POST", "/", a, `{"name":"amigos","members":[]}`, nil); rec.Code != http.StatusConflict {
		t.Fatalf("duplicate name: want 409, got %d", rec.Code)
	}
	// b leaves.
	if rec = call(t, st, groupLeaveHandler, "POST", "/", b, "", id); rec.Code != http.StatusNoContent {
		t.Fatalf("leave: %d %s", rec.Code, rec.Body)
	}
	if rec = call(t, st, groupGetHandler, "GET", "/", b, "", id); rec.Code != http.StatusNotFound {
		t.Fatalf("after leaving: want 404, got %d", rec.Code)
	}
}

func TestDirectoryShowsOnlyIDAndName(t *testing.T) {
	key := []byte("test-signing-key")
	st := multiUserStorage(t, key, "ana", "bruno", "carla")
	rec := call(t, st, directoryHandler, "GET", "/?q=AR", tokenFor(t, 1, "ana", key), "", nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("%d %s", rec.Code, rec.Body)
	}
	body := rec.Body.String()
	if !strings.Contains(body, `"carla"`) || strings.Contains(body, `"ana"`) ||
		strings.Contains(body, "scope") || strings.Contains(body, "perm") {
		t.Fatalf("want only carla (not self), id+name only: %s", body)
	}
}

func TestCreatingGroupsNeedsThePermissionAndAdminsManageAll(t *testing.T) {
	key := []byte("test-signing-key")
	st := multiUserStorage(t, key, "a", "b", "c", "admin")
	// b may share but not create groups; "admin" is an admin.
	share := users.Permissions{Share: true, Download: true}
	if err := st.Users.Update(&users.User{ID: 2, Perm: share}, "Perm"); err != nil {
		t.Fatal(err)
	}
	if err := st.Users.Update(&users.User{ID: 4, Perm: users.Permissions{Admin: true}}, "Perm"); err != nil {
		t.Fatal(err)
	}
	ta, tb, tadm := tokenFor(t, 1, "a", key), tokenFor(t, 2, "b", key), tokenFor(t, 4, "admin", key)

	if rec := call(t, st, groupCreateHandler, "POST", "/", tb, `{"name":"X","members":[]}`, nil); rec.Code != http.StatusForbidden {
		t.Fatalf("without the permission: want 403, got %d", rec.Code)
	}
	// Someone without it still uses the directory to share.
	if rec := call(t, st, directoryHandler, "GET", "/?q=", tb, "", nil); rec.Code != http.StatusOK {
		t.Fatalf("directory for sharing: %d", rec.Code)
	}
	// A non-admin cannot name another owner.
	if rec := call(t, st, groupCreateHandler, "POST", "/", ta, `{"name":"Y","members":[],"ownerId":3}`, nil); rec.Code != http.StatusForbidden {
		t.Fatalf("non-admin ownerId: want 403, got %d", rec.Code)
	}
	// The admin creates a group for c.
	rec := call(t, st, groupCreateHandler, "POST", "/", tadm, `{"name":"Financeiro","members":[1]}`, nil)
	if rec.Code != http.StatusOK {
		t.Fatalf("admin create: %d %s", rec.Code, rec.Body)
	}
	rec = call(t, st, groupCreateHandler, "POST", "/", tadm, `{"name":"Equipe","members":[2],"ownerId":3}`, nil)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"username":"c"`) {
		t.Fatalf("admin creates for c: %d %s", rec.Code, rec.Body)
	}
	var g groupResponse
	_ = json.Unmarshal(rec.Body.Bytes(), &g)
	id := map[string]string{"id": strconv.Itoa(int(g.ID))}
	// The owner may not hand it over; the admin may.
	if rec := call(t, st, groupUpdateHandler, "PUT", "/", tokenFor(t, 3, "c", key), `{"name":"Equipe","members":[2],"ownerId":1}`, id); rec.Code != http.StatusForbidden {
		t.Fatalf("owner changing owner: want 403, got %d", rec.Code)
	}
	if rec := call(t, st, groupUpdateHandler, "PUT", "/", tadm, `{"name":"Equipe","members":[2,3],"ownerId":1}`, id); rec.Code != http.StatusOK ||
		!strings.Contains(rec.Body.String(), `"owner":{"id":1,"username":"a"}`) {
		t.Fatalf("admin hands over: %d %s", rec.Code, rec.Body)
	}
	// What is shared with the group.
	if err := st.Grants.Save(&grants.Grant{OwnerUserID: 3, Path: "/Docs", IsDir: true, GranteeGroupID: g.ID, Mode: grants.ModeRead}); err != nil {
		t.Fatal(err)
	}
	rec = call(t, st, groupGrantsHandler, "GET", "/", tadm, "", id)
	if rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"name":"Docs"`) || !strings.Contains(rec.Body.String(), `"mode":"read"`) {
		t.Fatalf("group grants: %d %s", rec.Code, rec.Body)
	}
	if rec := call(t, st, groupGrantsHandler, "GET", "/", tb, "", id); rec.Code != http.StatusForbidden {
		t.Fatalf("a member is not the owner: want 403, got %d", rec.Code)
	}
}
