package fbhttp

import (
	"net/http"
	"net/http/httptest"
	"testing"
	"testing/fstest"

	fbAuth "github.com/brunoamaral507/file-browser-sync/server/auth"
	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
)

// HEAD is GET without the body, and the page answered 404 to it while
// answering 200 to GET. Anything that probes with HEAD — which is what an
// uptime check reaches for by default — therefore read the site as down.
// Seen on the first real deployment, 2026-11-27: `curl -I` through the
// domain came back 404 while the browser worked.
func TestHeadOnThePageIsAnsweredLikeGet(t *testing.T) {
	e := newShareEnv(t)
	// The page goes through the same wrapper as every other route, which
	// resolves the instance's auth method: without one saved it answers 500
	// before reaching the handler under test.
	set, err := e.st.Settings.Get()
	if err != nil {
		t.Fatal(err)
	}
	set.AuthMethod = fbAuth.MethodJSONAuth
	if err := e.st.Settings.Save(set); err != nil {
		t.Fatal(err)
	}
	if err := e.st.Auth.Save(&fbAuth.JSONAuth{}); err != nil {
		t.Fatal(err)
	}

	assets := fstest.MapFS{
		"public/index.html": &fstest.MapFile{
			Data: []byte(`<html lang="[{[ .Locale ]}]"></html>`),
		},
	}
	h, err := NewHandler(nil, diskcache.NewNoOp(), nil, e.st, e.server, assets, nil)
	if err != nil {
		t.Fatal(err)
	}

	for _, method := range []string{http.MethodGet, http.MethodHead} {
		req, err := http.NewRequest(method, "/", nil)
		if err != nil {
			t.Fatal(err)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Errorf("%s / = %d; want 200", method, rec.Code)
		}
	}
}
