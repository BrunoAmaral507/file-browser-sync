package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
)

// versionOfIn is versionFileIn for a file that lives in a subdirectory of the
// folder: its versions land in .stversions/<subdirs>/<name>~<stamp><ext>.
func versionOfIn(t *testing.T, absFolderRoot, relPath string) (found bool, content string) {
	t.Helper()
	dir := filepath.Join(absFolderRoot, ".stversions", filepath.Dir(relPath))
	base := filepath.Base(relPath)
	ext := filepath.Ext(base)
	stem := strings.TrimSuffix(base, ext)
	entries, err := os.ReadDir(dir)
	if os.IsNotExist(err) {
		return false, ""
	}
	if err != nil {
		t.Fatalf("ReadDir %s: %v", dir, err)
	}
	for _, e := range entries {
		if strings.HasPrefix(e.Name(), stem+"~") && strings.HasSuffix(e.Name(), ext) {
			b, readErr := os.ReadFile(filepath.Join(dir, e.Name()))
			if readErr != nil {
				t.Fatalf("ReadFile: %v", readErr)
			}
			return true, string(b)
		}
	}
	return false, ""
}

// The gap this closes: only the top-level destination used to be archived, so
// a directory copied over an existing directory replaced the files inside it
// one by one with nothing kept. Both halves matter — the clobbered file gets a
// version, the untouched neighbour does not.
func TestPatchCopyIntoExistingDirectoryArchivesEachFileItReplaces(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	folderRoot := filepath.Join(userScope, "fotos")
	mkdirAll(t, filepath.Join(folderRoot, "viagem", "dia1"))
	mkdirAll(t, filepath.Join(folderRoot, "nova", "dia1"))
	write(t, filepath.Join(folderRoot, "viagem", "dia1", "foto.txt"), "destino original")
	write(t, filepath.Join(folderRoot, "viagem", "nota.txt"), "so no destino")
	write(t, filepath.Join(folderRoot, "nova", "dia1", "foto.txt"), "conteudo novo")

	req, _ := http.NewRequest(http.MethodPatch,
		"/fotos/nova?action=copy&destination=%2Ffotos%2Fviagem&override=true", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourcePatchHandler(diskcache.NewNoOp(), syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code >= 300 {
		t.Fatalf("PATCH copy status = %d, body = %q", rec.Code, rec.Body.String())
	}

	if got, _ := os.ReadFile(filepath.Join(folderRoot, "viagem", "dia1", "foto.txt")); string(got) != "conteudo novo" {
		t.Errorf("live file = %q, want the copied content", got)
	}
	found, content := versionOfIn(t, folderRoot, "viagem/dia1/foto.txt")
	if !found {
		t.Fatalf("VULNERABLE: a recursive copy over an existing directory replaced viagem/dia1/foto.txt with no version kept")
	}
	if content != "destino original" {
		t.Errorf("archived content = %q, want the ORIGINAL destination content", content)
	}
	// A file the merge never touched is not a version of anything.
	if found, _ := versionOfIn(t, folderRoot, "viagem/nota.txt"); found {
		t.Error("a file the copy did not replace must not be archived")
	}
	if got, _ := os.ReadFile(filepath.Join(folderRoot, "viagem", "nota.txt")); string(got) != "so no destino" {
		t.Errorf("untouched neighbour = %q", got)
	}
}

// Same for a move: Rename refuses a non-empty destination directory, so
// MoveFile falls back to the very same merging copy (fileutils/file.go).
func TestPatchRenameIntoExistingDirectoryArchivesEachFileItReplaces(t *testing.T) {
	userScope, st, syncService, signed := archiveTestFixture(t, 5)
	folderRoot := filepath.Join(userScope, "fotos")
	mkdirAll(t, filepath.Join(folderRoot, "viagem"))
	mkdirAll(t, filepath.Join(folderRoot, "nova"))
	write(t, filepath.Join(folderRoot, "viagem", "foto.txt"), "destino original")
	write(t, filepath.Join(folderRoot, "nova", "foto.txt"), "conteudo novo")

	req, _ := http.NewRequest(http.MethodPatch,
		"/fotos/nova?action=rename&destination=%2Ffotos%2Fviagem&override=true", http.NoBody)
	req.Header.Set("X-Auth", signed)
	rec := httptest.NewRecorder()
	handle(resourcePatchHandler(diskcache.NewNoOp(), syncService), "", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code >= 300 {
		t.Fatalf("PATCH rename status = %d, body = %q", rec.Code, rec.Body.String())
	}

	if got, _ := os.ReadFile(filepath.Join(folderRoot, "viagem", "foto.txt")); string(got) != "conteudo novo" {
		t.Errorf("live file = %q, want the moved content", got)
	}
	found, content := versionOfIn(t, folderRoot, "viagem/foto.txt")
	if !found {
		t.Fatalf("VULNERABLE: moving a directory onto an existing one replaced viagem/foto.txt with no version kept")
	}
	if content != "destino original" {
		t.Errorf("archived content = %q, want the ORIGINAL destination content", content)
	}
}

func mkdirAll(t *testing.T, p string) {
	t.Helper()
	if err := os.MkdirAll(p, 0o755); err != nil {
		t.Fatal(err)
	}
}

func write(t *testing.T, p, content string) {
	t.Helper()
	if err := os.WriteFile(p, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}
