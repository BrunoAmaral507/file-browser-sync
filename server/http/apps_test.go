package fbhttp

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func TestAppsListsAndServesOnlyInstallers(t *testing.T) {
	key := []byte("test-signing-key")
	st := quotaUserStorage(t, t.TempDir(), 0, key)
	signed := signToken(t, users.Permissions{}, key)

	apps := t.TempDir()
	for name, content := range map[string]string{
		"fbsync-desktop_0.1.0_amd64.deb": "deb",
		"File-Browser-Sync.AppImage":     "appimage",
		"file-browser-sync.apk":          "apk",
		"notes.txt":                      "not an installer",
	} {
		if err := os.WriteFile(filepath.Join(apps, name), []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Mkdir(filepath.Join(apps, "sub.deb"), 0o755); err != nil {
		t.Fatal(err)
	}
	// Outside the directory: must never be reachable.
	if err := os.WriteFile(filepath.Join(filepath.Dir(apps), "secret.deb"), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	server := &settings.Server{AppsDir: apps}

	get := func(path string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(http.MethodGet, path, http.NoBody)
		req.Header.Set("X-Auth", signed)
		rec := httptest.NewRecorder()
		handle(appsHandler, "/api/apps", st, server).ServeHTTP(rec, req)
		return rec
	}

	rec := get("/api/apps/")
	if rec.Code != http.StatusOK {
		t.Fatalf("list status %d", rec.Code)
	}
	var list []appInstaller
	if err := json.Unmarshal(rec.Body.Bytes(), &list); err != nil {
		t.Fatal(err)
	}
	kinds := map[string]string{}
	for _, a := range list {
		kinds[a.Name] = a.Platform + "/" + a.Kind
	}
	if len(list) != 3 || kinds["file-browser-sync.apk"] != "android/apk" ||
		kinds["File-Browser-Sync.AppImage"] != "linux/appimage" ||
		kinds["fbsync-desktop_0.1.0_amd64.deb"] != "linux/deb" {
		t.Fatalf("list = %+v, want the 3 installers only", list)
	}

	rec = get("/api/apps/file-browser-sync.apk")
	if rec.Code != http.StatusOK || rec.Body.String() != "apk" ||
		rec.Header().Get("Content-Type") != "application/vnd.android.package-archive" {
		t.Fatalf("download: %d %q %q", rec.Code, rec.Body.String(), rec.Header().Get("Content-Type"))
	}

	for _, bad := range []string{"/api/apps/notes.txt", "/api/apps/../secret.deb", "/api/apps/sub.deb"} {
		if rec := get(bad); rec.Code != http.StatusNotFound {
			t.Errorf("GET %s = %d, want 404", bad, rec.Code)
		}
	}
}

func TestAppsWithoutDirOffersNothing(t *testing.T) {
	key := []byte("test-signing-key")
	st := quotaUserStorage(t, t.TempDir(), 0, key)
	req, _ := http.NewRequest(http.MethodGet, "/api/apps/", http.NoBody)
	req.Header.Set("X-Auth", signToken(t, users.Permissions{}, key))
	rec := httptest.NewRecorder()
	handle(appsHandler, "/api/apps", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code != http.StatusOK || rec.Body.String() != "[]" {
		t.Fatalf("got %d %q, want 200 []", rec.Code, rec.Body.String())
	}
}

func TestAppsNeedsLogin(t *testing.T) {
	key := []byte("test-signing-key")
	st := quotaUserStorage(t, t.TempDir(), 0, key)
	req, _ := http.NewRequest(http.MethodGet, "/api/apps/", http.NoBody)
	rec := httptest.NewRecorder()
	handle(appsHandler, "/api/apps", st, &settings.Server{AppsDir: t.TempDir()}).ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("anonymous list = %d, want 401", rec.Code)
	}
}
