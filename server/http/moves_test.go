package fbhttp

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/brunoamaral507/file-browser-sync/server/grants"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

func TestWritesThroughAShareLandAndAreNoticed(t *testing.T) {
	freshDirSizes(t)
	e := newShareEnv(t)
	api := apiOf(t, e)
	e.grant(&grants.Grant{OwnerUserID: 1, Path: "/Projetos", IsDir: true, GranteeUserID: 2, Mode: grants.ModeWrite})
	a, b := e.token(1, "a"), e.token(2, "b")

	if rec := api(b, "POST", "/api/resources/Projetos/Minha%20Pasta/", ""); rec.Code != 200 {
		t.Fatalf("new folder: %d %s", rec.Code, rec.Body)
	}
	dir := filepath.Join(e.root, "a", "Projetos", "Minha Pasta")
	if fi, err := os.Stat(dir); err != nil || !fi.IsDir() {
		t.Fatalf("a new folder in a share must be a folder: %v %v", fi, err)
	}

	size := func() string { return api(a, "GET", "/api/size/Projetos/Minha%20Pasta", "").Body.String() }
	if !strings.Contains(size(), `"bytes":0`) {
		t.Fatal(size())
	}
	write(t, filepath.Join(e.root, "b", "x.txt"), "12345")
	// The web encodes the destination twice.
	if rec := api(b, "PATCH", "/api/resources/x.txt?action=copy&destination=%2FProjetos%2FMinha%2520Pasta%2Fx.txt", ""); rec.Code != 200 {
		t.Fatalf("copy: %d %s", rec.Code, rec.Body)
	}
	if !strings.Contains(size(), `"bytes":5`) {
		t.Fatalf("copied into the share, not noticed: %s", size())
	}
	if rec := api(b, "POST", "/api/resources/Projetos/Minha%20Pasta/y.txt", "123"); rec.Code != 200 {
		t.Fatalf("upload: %d %s", rec.Code, rec.Body)
	}
	if !strings.Contains(size(), `"bytes":8`) {
		t.Fatalf("written through the share, not noticed: %s", size())
	}
}

func TestSyncedFolderIsNotMovedFromUnderItsDevices(t *testing.T) {
	e := newShareEnv(t)
	api := apiOf(t, e)
	mkdirAll(t, filepath.Join(e.root, "a", "Casa", "Fotos", "2024"))
	folder := &fbsync.SyncFolder{ID: "f", STFolderID: "st", PathRelative: "/Casa/Fotos"}
	if err := e.st.Sync.ForUser(1).SaveFolder(folder); err != nil {
		t.Fatal(err)
	}
	a := e.token(1, "a")
	for src, want := range map[string]int{"Casa/Fotos": 409, "Casa": 409, "Projetos/sub": 200} {
		rec := api(a, "PATCH", "/api/resources/"+src+"?action=rename&destination=%2FNovo", "")
		if rec.Code != want || (want == 409) != strings.Contains(rec.Body.String(), "(synced folder)") {
			t.Errorf("%s: %d %s, want %d", src, rec.Code, rec.Body, want)
		}
	}
	// What is inside a synced folder moves as always.
	svc := fbsync.NewService(e.st.Sync, e.st.Users, e.root, false, nil)
	if err := svc.RefuseIfSynced(1, "/Casa/Fotos/2024"); err != nil {
		t.Error(err)
	}
}
