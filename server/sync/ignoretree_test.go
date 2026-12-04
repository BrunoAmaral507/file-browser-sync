package sync

import (
	"os"
	"path/filepath"
	"testing"
)

func mustWriteFile(t *testing.T, path string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatalf("MkdirAll: %v", err)
	}
	if err := os.WriteFile(path, []byte("x"), 0o644); err != nil {
		t.Fatalf("WriteFile: %v", err)
	}
}

func findChild(t *testing.T, node *FolderTree, name string) *FolderTree {
	t.Helper()
	for _, e := range node.Entries {
		if e.Name == name {
			return e
		}
	}
	t.Fatalf("no child named %q under %q (entries: %v)", name, node.Path, node.Entries)
	return nil
}

func TestBuildFolderTreeMarksMatchingFilesAsIgnored(t *testing.T) {
	root := t.TempDir()
	mustWriteFile(t, filepath.Join(root, "photo.jpg"))
	mustWriteFile(t, filepath.Join(root, "cache.tmp"))

	rules, err := compileIgnoreRules([]string{"*.tmp"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	tree, err := buildFolderTree(root, rules)
	if err != nil {
		t.Fatalf("buildFolderTree: %v", err)
	}

	if findChild(t, tree, "photo.jpg").Ignored {
		t.Error("photo.jpg should not be ignored")
	}
	if !findChild(t, tree, "cache.tmp").Ignored {
		t.Error("cache.tmp should be ignored")
	}
}

// VULNERABLE regression this guards against: a file genuinely inside an
// excluded directory (e.g. node_modules/left-pad/index.js) must not show up
// as a normal, synced file in this read-only view. What covers it is the
// "pattern/**" form every line also compiles to (see compileIgnoreRules),
// the same expansion Syncthing does — not inheritance from the parent
// entry, which would also bury a "!" line that re-includes one file.
func TestBuildFolderTreePropagatesIgnoredDirectoryToChildren(t *testing.T) {
	root := t.TempDir()
	mustWriteFile(t, filepath.Join(root, "node_modules", "left-pad", "index.js"))
	mustWriteFile(t, filepath.Join(root, "src", "main.js"))

	rules, err := compileIgnoreRules([]string{"node_modules"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	tree, err := buildFolderTree(root, rules)
	if err != nil {
		t.Fatalf("buildFolderTree: %v", err)
	}

	nodeModules := findChild(t, tree, "node_modules")
	if !nodeModules.Ignored {
		t.Fatal("node_modules itself should be ignored")
	}
	leftPad := findChild(t, nodeModules, "left-pad")
	if !leftPad.Ignored {
		t.Error("left-pad (child of an ignored directory) should be ignored too")
	}
	indexJS := findChild(t, leftPad, "index.js")
	if !indexJS.Ignored {
		t.Error("index.js (grandchild of an ignored directory) should be ignored too")
	}

	if findChild(t, tree, "src").Ignored {
		t.Error("src should not be ignored")
	}
	if findChild(t, findChild(t, tree, "src"), "main.js").Ignored {
		t.Error("src/main.js should not be ignored")
	}
}

func TestBuildFolderTreeSkipsInternalMarkerAndVersionsDirs(t *testing.T) {
	root := t.TempDir()
	mustWriteFile(t, filepath.Join(root, stFolderMarker))
	mustWriteFile(t, filepath.Join(root, versionsDirName, "photo.jpg~20260101-000000"))
	mustWriteFile(t, filepath.Join(root, ".stignore"))
	mustWriteFile(t, filepath.Join(root, ".syncthing.photo.jpg.tmp"))
	mustWriteFile(t, filepath.Join(root, "photo.jpg"))

	tree, err := buildFolderTree(root, nil)
	if err != nil {
		t.Fatalf("buildFolderTree: %v", err)
	}

	if len(tree.Entries) != 1 {
		t.Fatalf("expected only photo.jpg to appear, got %v", tree.Entries)
	}
	if tree.Entries[0].Name != "photo.jpg" {
		t.Errorf("expected photo.jpg, got %q", tree.Entries[0].Name)
	}
}
