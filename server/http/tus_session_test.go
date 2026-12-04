package fbhttp

import (
	"bytes"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

func (f *tusTestFixture) do(t *testing.T, method, url, key string, offset int, body io.Reader) *http.Response {
	t.Helper()
	req, err := http.NewRequest(method, url, body)
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("X-Auth", f.token)
	if key != "" {
		req.Header.Set("Upload-Key", key)
	}
	switch method {
	case http.MethodPost:
		req.Header.Set("Upload-Length", strconv.Itoa(offset))
	case http.MethodPatch:
		req.Header.Set("Content-Type", "application/offset+octet-stream")
		req.Header.Set("Upload-Offset", strconv.Itoa(offset))
	}
	res, err := f.client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	_ = res.Body.Close()
	return res
}

func TestUploadKeyIsRecognisedAndForeignOneRefused(t *testing.T) {
	f := newTusTestFixture(t)
	base := f.srv.URL + "/api/tus/v.bin"
	if res := f.do(t, "POST", base+"?override=true", "k-1", 10, nil); res.StatusCode != 201 {
		t.Fatal(res.Status)
	}
	if res := f.do(t, "PATCH", base+"?upload=k-1", "", 0, strings.NewReader("aaaaa")); res.StatusCode != 204 {
		t.Fatal(res.Status)
	}
	res := f.do(t, "HEAD", base+"?upload=k-1", "", 0, nil)
	if res.StatusCode != 200 || res.Header.Get("Upload-Key") != "k-1" || res.Header.Get("Upload-Offset") != "5" {
		t.Fatalf("HEAD: %s %v", res.Status, res.Header)
	}
	// Replaced by another upload that got to the very same offset: the first
	// must not continue it.
	f.do(t, "POST", base+"?override=true", "k-2", 10, nil)
	f.do(t, "PATCH", base+"?upload=k-2", "", 0, strings.NewReader("bbbbb"))
	for _, m := range []string{"PATCH", "HEAD"} {
		if res := f.do(t, m, base+"?upload=k-1", "", 5, strings.NewReader("aaaaa")); res.StatusCode != 423 {
			t.Errorf("%s of the replaced upload: %s", m, res.Status)
		}
	}
	if res := f.do(t, "PATCH", base+"?upload=k-2", "", 5, strings.NewReader("bbbbb")); res.StatusCode != 204 {
		t.Fatal(res.Status)
	}
	if got, _ := os.ReadFile(filepath.Join(f.scope, "v.bin")); string(got) != "bbbbbbbbbb" {
		t.Fatalf("mixed: %q", got)
	}
}

// What happened on 2026-12-01: an upload restarted while a chunk of the
// previous attempt was still arriving.
func TestRestartWaitsForTheChunkBeingWritten(t *testing.T) {
	f := newTusTestFixture(t)
	base := f.srv.URL + "/api/tus/v.bin"
	half := 1 << 20
	f.do(t, "POST", base+"?override=true", "old", 2*half, nil)

	pr, pw := io.Pipe()
	old := make(chan struct{})
	go func() {
		defer close(old)
		req, _ := http.NewRequest("PATCH", base+"?upload=old", pr)
		req.Header.Set("X-Auth", f.token)
		req.Header.Set("Content-Type", "application/offset+octet-stream")
		req.Header.Set("Upload-Offset", "0")
		if res, err := f.client.Do(req); err == nil {
			_ = res.Body.Close()
		}
	}()
	if _, err := pw.Write(bytes.Repeat([]byte("a"), half/2)); err != nil {
		t.Fatal(err)
	}

	restarted := make(chan struct{})
	go func() {
		f.do(t, "POST", base+"?override=true", "new", 2*half, nil)
		close(restarted)
	}()
	select {
	case <-restarted:
		t.Fatal("restarted under a chunk still being written")
	case <-time.After(300 * time.Millisecond):
	}
	_, _ = pw.Write(bytes.Repeat([]byte("a"), half/2))
	_ = pw.Close()
	<-old
	<-restarted

	want := bytes.Repeat([]byte("b"), 2*half)
	if res := f.do(t, "PATCH", base+"?upload=new", "", 0, bytes.NewReader(want)); res.StatusCode != 204 {
		t.Fatal(res.Status)
	}
	if got, _ := os.ReadFile(filepath.Join(f.scope, "v.bin")); !bytes.Equal(got, want) {
		t.Fatal("content of two uploads mixed")
	}
	if len(tusLocks.held) != 0 {
		t.Fatalf("locks left behind: %d", len(tusLocks.held))
	}
}
