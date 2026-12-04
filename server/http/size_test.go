package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func TestSizeCountsFilesButNotVersionsOrSyncthingFiles(t *testing.T) {
	scope := t.TempDir()
	write := func(rel string, n int) {
		p := filepath.Join(scope, rel)
		if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(p, []byte(strings.Repeat("x", n)), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write("Pasta/a.txt", 100)
	write("Pasta/sub/b.txt", 50)
	write("Pasta/.stversions/a~20260101-000000.txt", 999)
	write("Pasta/.stignore", 7)
	write("Pasta/.syncthing.c.txt.tmp", 9)
	write("Outra/z.txt", 5000)

	key := []byte("test-signing-key")
	st := quotaUserStorage(t, scope, 0, key)
	signed := signToken(t, users.Permissions{Create: true, Modify: true}, key)
	req, _ := http.NewRequest(http.MethodGet, "/Pasta", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(sizeHandler, "", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body.String())
	}
	if body := rec.Body.String(); !strings.Contains(body, `"bytes":150`) ||
		!strings.Contains(body, `"files":2`) || !strings.Contains(body, `"partial":false`) {
		t.Fatalf("want 150 bytes in 2 files, got %s", body)
	}
}

func TestSizeOfMissingFolderIs404(t *testing.T) {
	key := []byte("test-signing-key")
	st := quotaUserStorage(t, t.TempDir(), 0, key)
	signed := signToken(t, users.Permissions{}, key)
	req, _ := http.NewRequest(http.MethodGet, "/nao-existe", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(sizeHandler, "", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status %d, want 404", rec.Code)
	}
}
