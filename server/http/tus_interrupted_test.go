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

// An upload cut halfway (page reloaded, connection lost) never shows a half
// file under the real name, and one replacing a file leaves the original
// whole until the last byte is in; the same file sent again continues from
// where it stopped (HEAD gives the offset).
func TestInterruptedUploadNeverTouchesTheRealFile(t *testing.T) {
	root := t.TempDir()
	scope := filepath.Join(root, "user")
	if err := os.MkdirAll(scope, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(scope, "doc.txt"), []byte("original"), 0o644); err != nil {
		t.Fatal(err)
	}
	key := []byte("test-signing-key")
	perm := users.Permissions{Create: true, Modify: true}
	st := scopedUserStorage(t, scope, perm, key)
	signed := signToken(t, perm, key)
	cache := newMemoryUploadCache()
	t.Cleanup(cache.Close)
	server := &settings.Server{}
	post := handle(tusPostHandler(cache, nil), "", st, server)
	head := handle(tusHeadHandler(cache), "", st, server)
	patch := handle(tusPatchHandler(cache, nil), "", st, server)

	do := func(h http.Handler, method, offset, body string) *httptest.ResponseRecorder {
		req, _ := http.NewRequest(method, "/doc.txt?override=true", strings.NewReader(body))
		req.Header.Set("X-Auth", signed)
		if method == http.MethodPost {
			req.Header.Set("Upload-Length", "10")
		}
		if method == http.MethodPatch {
			req.Header.Set("Content-Type", "application/offset+octet-stream")
			req.Header.Set("Upload-Offset", offset)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec
	}
	read := func() string {
		b, _ := os.ReadFile(filepath.Join(scope, "doc.txt"))
		return string(b)
	}

	if rec := do(post, http.MethodPost, "", ""); rec.Code != http.StatusCreated {
		t.Fatalf("POST: %d %s", rec.Code, rec.Body)
	}
	if got := read(); got != "original" {
		t.Fatalf("starting a replacement must not empty the original: %q", got)
	}
	if rec := do(patch, http.MethodPatch, "0", "novo-"); rec.Code != http.StatusNoContent {
		t.Fatalf("first half: %d %s", rec.Code, rec.Body)
	}
	if got := read(); got != "original" {
		t.Fatalf("halfway, the original stays whole: %q", got)
	}
	// "Reloaded": the client asks where it stopped and continues.
	rec := do(head, http.MethodHead, "", "")
	if rec.Code != http.StatusOK || rec.Header().Get("Upload-Offset") != "5" {
		t.Fatalf("HEAD: %d offset=%q", rec.Code, rec.Header().Get("Upload-Offset"))
	}
	if rec := do(patch, http.MethodPatch, "5", "texto"); rec.Code != http.StatusNoContent {
		t.Fatalf("second half: %d %s", rec.Code, rec.Body)
	}
	if got := read(); got != "novo-texto" {
		t.Fatalf("complete: want the new content, got %q", got)
	}
	if _, err := os.Stat(filepath.Join(scope, ".syncthing.doc.txt.fbupload.tmp")); err == nil {
		t.Fatal("the temp file must be gone once complete")
	}
}
