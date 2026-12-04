package sync

import (
	"strings"

	"github.com/gobwas/glob"
)

// ignoreRule is one compiled pattern from a folder's .stignore patterns.
// One line yields one or two of these — see compileIgnoreRules.
type ignoreRule struct {
	negate  bool
	pattern *glob.Pattern
}

// ignoreRuleSet is a folder's whole compiled pattern list, in file order —
// order matters (see Matches).
type ignoreRuleSet []ignoreRule

// compileIgnoreRules compiles raw .stignore pattern lines (as returned by
// Service.ListIgnorePatterns) into matchable rules, replicating Syncthing's
// own .stignore semantics (third_party/syncthing/lib/ignore/ignore.go) for a
// read-only tree view — all of it except the "(?i)" and "(?d)" modifiers,
// which compile as literal text here and so never match:
//   - a pattern starting with "/" matches only from the folder root.
//   - a pattern with no leading "/" implicitly matches at any depth (as if
//     also written "**/pattern").
//   - a pattern also covers everything inside what it matches: Syncthing
//     adds a second pattern, "line/**", for every line that is not already
//     a "/**" (parseIgnoreFile), so ignoring "/build" ignores "build/x.o"
//     without anyone walking the tree. A line ending in "/" only gets that
//     second form.
//   - a "!" prefix re-includes a path a LATER pattern would ignore.
//   - the FIRST pattern that matches a given path wins and the rest are
//     never consulted (Matcher.Match returns on the first hit), so a "!"
//     line only has an effect above the pattern it carves out of.
//
// Blank lines and "//"-comment lines are skipped.
func compileIgnoreRules(patterns []string) (ignoreRuleSet, error) {
	rules := make(ignoreRuleSet, 0, 2*len(patterns))
	for _, raw := range patterns {
		line := strings.TrimSpace(raw)
		if line == "" || strings.HasPrefix(line, "//") {
			continue
		}

		negate := false
		if strings.HasPrefix(line, "!") {
			negate = true
			line = line[1:]
		}

		// Syncthing's own expansion of one line into the forms it matches,
		// in its order.
		var forms []string
		switch {
		case strings.HasSuffix(line, "/**"):
			forms = []string{line}
		case strings.HasSuffix(line, "/"):
			forms = []string{line + "**"}
		default:
			forms = []string{line, line + "/**"}
		}

		for _, form := range forms {
			globPattern := strings.TrimPrefix(form, "/")
			if !strings.HasPrefix(form, "/") {
				// An explicit "**/" prefix is dropped first: Syncthing
				// compiles such a line both with and without it, which is
				// what the alternation below means anyway.
				form = strings.TrimPrefix(form, "**/")
				// "{**/,}" (not a bare "**/" prefix) so this also matches at
				// the folder root itself: "**/" alone requires a literal "/"
				// after whatever "**" consumed, which a zero-depth match can
				// never provide — the alternation's empty branch covers that
				// case instead.
				globPattern = "{**/,}" + form
			}
			g, err := glob.Compile(globPattern, '/')
			if err != nil {
				return nil, err
			}
			rules = append(rules, ignoreRule{negate: negate, pattern: g})
		}
	}
	return rules, nil
}

// Matches reports whether relPath (folder-root-relative, "/"-separated, no
// leading slash) is ignored — the FIRST rule that matches relPath decides,
// like Syncthing's own Matcher.Match, which returns on the first hit. Order
// is the user's: a "!" line placed after the pattern it means to carve out
// of does nothing, there as here.
func (rules ignoreRuleSet) Matches(relPath string) bool {
	for _, rule := range rules {
		if rule.pattern.Match(relPath) {
			return !rule.negate
		}
	}
	return false
}
