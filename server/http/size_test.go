package fbhttp

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func TestSizeCountsFilesButNotVersionsOrSyncthingFiles(t *testing.T) {
	freshDirSizes(t)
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

// freshDirSizes: test stores all have user 1 and an empty scope, so the
// remembered sizes would leak from one test to the next.
func freshDirSizes(t *testing.T) {
	t.Helper()
	old := dirSizes
	dirSizes = &dirSizeCache{ttl: dirSizeTTL, m: map[string]map[uint]folderSize{}, at: map[string]time.Time{}}
	t.Cleanup(func() { dirSizes = old })
}

func TestSizeChildrenRemembersAndForgets(t *testing.T) {
	freshDirSizes(t)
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
	write("Jogos/A/a.bin", 100)
	write("Jogos/A/fundo/b.bin", 50)
	write("Jogos/B/c.bin", 7)
	write("Jogos/solto.txt", 3)

	key := []byte("test-signing-key")
	st := quotaUserStorage(t, scope, 0, key)
	signed := signToken(t, users.Permissions{}, key)
	ask := func() folderSize {
		t.Helper()
		req, _ := http.NewRequest(http.MethodGet, "/Jogos?children=1", http.NoBody)
		req.Header.Set("X-Auth", signed)
		rec := httptest.NewRecorder()
		handle(sizeHandler, "", st, &settings.Server{}).ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("status %d: %s", rec.Code, rec.Body.String())
		}
		var out folderSize
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		return out
	}

	got := ask()
	if got.Bytes != 160 || got.Partial || got.Children["A"].Bytes != 150 || got.Children["B"].Bytes != 7 || len(got.Children) != 2 {
		t.Fatalf("first walk: %+v", got)
	}

	// Changed behind the server's back (Samba): the remembered size stays.
	write("Jogos/A/fundo/novo.bin", 1000)
	if got := ask(); got.Children["A"].Bytes != 150 {
		t.Fatalf("want the remembered 150, got %+v", got)
	}

	// Told about it (a web write, a Syncthing event): A and Jogos are
	// walked again; B is still remembered, so a walk with no time left
	// still has it — a partial walk continues where it stopped.
	ForgetDirSize(filepath.Join("/", "Jogos", "A", "fundo", "novo.bin"))
	old := sizeWalkLimit
	sizeWalkLimit = -time.Second
	t.Cleanup(func() { sizeWalkLimit = old })
	got = ask()
	if _, ok := got.Children["A"]; ok || !got.Partial || got.Children["B"].Bytes != 7 {
		t.Fatalf("no time left: want only B (remembered) and partial, got %+v", got)
	}
	sizeWalkLimit = old
	if got := ask(); got.Children["A"].Bytes != 1150 || got.Bytes != 1160 || got.Partial {
		t.Fatalf("after forgetting: %+v", got)
	}
}
