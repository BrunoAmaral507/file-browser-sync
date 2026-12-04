package sync

import (
	"os"
	"path/filepath"
	"sort"
	"strings"
	"testing"
)

func TestCompileIgnoreRulesSimplePatternMatchesAnywhere(t *testing.T) {
	rules, err := compileIgnoreRules([]string{"*.tmp"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	if !rules.Matches("cache.tmp") {
		t.Error("expected cache.tmp to be ignored at the root")
	}
	if !rules.Matches("sub/dir/cache.tmp") {
		t.Error("expected a nested cache.tmp to be ignored too")
	}
	if rules.Matches("cache.txt") {
		t.Error("cache.txt should not be ignored")
	}
}

func TestCompileIgnoreRulesRootedPatternMatchesOnlyAtRoot(t *testing.T) {
	rules, err := compileIgnoreRules([]string{"/build"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	if !rules.Matches("build") {
		t.Error("expected root-level build to be ignored")
	}
	// VULNERABLE regression this guards against: a rooted pattern
	// ("/build") must NOT also match a same-named directory nested deeper
	// (e.g. "app/build") — that's exactly the distinction a leading "/"
	// exists to make in a real .stignore file.
	if rules.Matches("app/build") {
		t.Error("a rooted pattern must not match a nested directory of the same name")
	}
}

func TestCompileIgnoreRulesImplicitPatternMatchesAtAnyDepth(t *testing.T) {
	rules, err := compileIgnoreRules([]string{"node_modules"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	if !rules.Matches("node_modules") {
		t.Error("expected root-level node_modules to be ignored")
	}
	if !rules.Matches("packages/app/node_modules") {
		t.Error("expected a nested node_modules to be ignored too (implicit **/ prefix)")
	}
}

func TestCompileIgnoreRulesNegationReincludesAPath(t *testing.T) {
	rules, err := compileIgnoreRules([]string{"!important.log", "*.log"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	if !rules.Matches("debug.log") {
		t.Error("expected debug.log to be ignored")
	}
	// A "!" line above the broad pattern carves a hole in it — the order
	// Syncthing's own documentation tells users to write.
	if rules.Matches("important.log") {
		t.Error("expected important.log to be re-included by the negation pattern")
	}
}

func TestCompileIgnoreRulesFirstMatchWins(t *testing.T) {
	rules, err := compileIgnoreRules([]string{"*.log", "!important.log"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	// Same two patterns, opposite order: Syncthing returns on the FIRST
	// match, so "*.log" decides and the "!" line below it is dead.
	//
	// The regression this guards against is the harmful direction: with
	// last-match-wins we answered "syncs" for a file Syncthing never
	// transfers, so the web listing showed it as fine and nothing ever
	// said otherwise.
	if !rules.Matches("important.log") {
		t.Error("a negation below the pattern it means to carve out of must not take effect")
	}
}

func TestCompileIgnoreRulesBlankAndCommentLinesAreSkipped(t *testing.T) {
	rules, err := compileIgnoreRules([]string{"", "  ", "// a comment", "*.bak"})
	if err != nil {
		t.Fatalf("compileIgnoreRules: %v", err)
	}
	// One real line, two compiled forms: the pattern itself and
	// "pattern/**", exactly as Syncthing expands it.
	if len(rules) != 2 {
		t.Fatalf("expected the one real pattern to compile to 2 forms, got %d", len(rules))
	}
	if !rules.Matches("draft.bak") {
		t.Error("expected the one real pattern to still be compiled and applied")
	}
}

// The listing marks exactly the rows the rules keep out of sync — and every
// row below an ignored directory.
func TestIgnoredNamesIn(t *testing.T) {
	t.Parallel()
	root := t.TempDir()
	for _, p := range []string{"a.sh", "b.txt", "build/x.o", "build/y.o", ".stignore", ".stfolder"} {
		full := filepath.Join(root, filepath.FromSlash(p))
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	rules, err := compileIgnoreRules([]string{"*.sh", "/build"})
	if err != nil {
		t.Fatal(err)
	}
	got, err := ignoredNamesIn(root, "", rules)
	if err != nil {
		t.Fatal(err)
	}
	sort.Strings(got)
	if strings.Join(got, ",") != "a.sh,build" {
		t.Fatalf("root: %v", got)
	}
	got, err = ignoredNamesIn(filepath.Join(root, "build"), "build", rules)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 {
		t.Fatalf("inside an ignored dir everything is ignored: %v", got)
	}
}

// A "!" line above an ignored directory re-includes that one file, and only
// it: verified against Syncthing's own lib/ignore in 2026-11-06. The whole
// directory used to be marked "not syncing" by inheritance, hiding the file
// that does sync; and inheritance alone, without the "pattern/**" form,
// would have said the opposite about the sibling.
func TestIgnoredNamesInHonoursAReincludeInsideAnIgnoredDir(t *testing.T) {
	t.Parallel()
	root := t.TempDir()
	for _, p := range []string{"build/keep.txt", "build/x.o"} {
		full := filepath.Join(root, filepath.FromSlash(p))
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	rules, err := compileIgnoreRules([]string{"!/build/keep.txt", "/build"})
	if err != nil {
		t.Fatal(err)
	}
	got, err := ignoredNamesIn(filepath.Join(root, "build"), "build", rules)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Join(got, ",") != "x.o" {
		t.Fatalf("only x.o is out of sync here, got %v", got)
	}

	// Without the re-include, the ignored directory does hide everything.
	rules, err = compileIgnoreRules([]string{"/build"})
	if err != nil {
		t.Fatal(err)
	}
	got, err = ignoredNamesIn(filepath.Join(root, "build"), "build", rules)
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 {
		t.Fatalf("an ignored dir with no re-include hides all of it, got %v", got)
	}
}
