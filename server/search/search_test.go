package search

import (
	"context"
	"os"
	"sort"
	"testing"

	"github.com/spf13/afero"
)

type allowAll struct{}

func (allowAll) Check(string) bool { return true }

func TestSearchSkipsVersionFolders(t *testing.T) {
	fs := afero.NewMemMapFs()
	for _, p := range []string{
		"/docs/relatorio.txt",
		"/docs/.stversions/relatorio~20261020-101010.txt",
		"/.stversions/relatorio-apagado~20261020-101010.txt",
		"/docs/.stfolder/relatorio-marker",
		"/docs/.syncthing.relatorio.txt.tmp",
	} {
		if err := afero.WriteFile(fs, p, []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	var found []string
	err := Search(context.Background(), fs, "/", "relatorio", allowAll{},
		func(p string, _ os.FileInfo) error {
			found = append(found, p)
			return nil
		})
	if err != nil {
		t.Fatal(err)
	}
	sort.Strings(found)
	if len(found) != 1 || found[0] != "docs/relatorio.txt" {
		t.Fatalf("found %v, want only docs/relatorio.txt", found)
	}
}

func TestSearchSkipsDeploymentPlaceholder(t *testing.T) {
	fs := afero.NewMemMapFs()
	for _, p := range []string{"/.fbsync-keep", "/projeto/.gitkeep"} {
		if err := afero.WriteFile(fs, p, nil, 0o644); err != nil {
			t.Fatal(err)
		}
	}

	var found []string
	err := Search(context.Background(), fs, "/", "keep", allowAll{},
		func(p string, _ os.FileInfo) error {
			found = append(found, p)
			return nil
		})
	if err != nil {
		t.Fatal(err)
	}
	// A user's own .gitkeep is a file like any other; only ours is hidden.
	if len(found) != 1 || found[0] != "projeto/.gitkeep" {
		t.Fatalf("found %v, want only projeto/.gitkeep", found)
	}
}
