package sync

import (
	"context"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// FolderTree is one node of a folder's real, on-disk directory structure —
// backs the read-only "what's actually mapped, and what of it is being
// skipped by ignore rules" view (Service.FolderTree). Path is relative to
// the FOLDER ROOT ("/" for the root itself), not the owner's whole Scope —
// the same namespace .stignore patterns themselves operate in.
type FolderTree struct {
	Name     string        `json:"name"`
	Path     string        `json:"path"`
	IsDir    bool          `json:"isDir"`
	Ignored  bool          `json:"ignored"`
	Size     int64         `json:"size,omitempty"`
	Modified *time.Time    `json:"modified,omitempty"`
	Entries  []*FolderTree `json:"entries,omitempty"`
}

// FolderTree walks id's real filesystem contents and marks which entries
// Syncthing's current ignore patterns exclude. A read-only complement to
// ListIgnorePatterns/SetIgnorePatterns (the free-text pattern editor):
// those answer "what are the rules"; this answers "given the rules, what's
// actually being skipped right now" — deliberately NOT built on Syncthing's
// own GET /rest/db/browse, which hides already-ignored entries instead of
// showing them (see model.go's completeIgnoredHere/FlagLocalIgnored) — the
// opposite of what this view needs.
func (s *Service) FolderTree(ctx context.Context, ownerUserID uint, id string) (*FolderTree, error) {
	folder, err := s.GetFolder(ownerUserID, id)
	if err != nil {
		return nil, err
	}
	absRoot, err := s.resolveScopedPath(ownerUserID, folder.PathRelative)
	if err != nil {
		return nil, err
	}
	patterns, err := s.ListIgnorePatterns(ctx, ownerUserID, id)
	if err != nil {
		return nil, err
	}
	rules, err := compileIgnoreRules(patterns)
	if err != nil {
		return nil, err
	}
	return buildFolderTree(absRoot, rules)
}

// isEngineInternal reports names the sync engine keeps inside every folder
// for itself — the disk marker, the old-versions directory, the ignore
// list and in-flight temp files. They are not the user's files: listed in
// the tree, the user could "ignore" or puzzle over them (".stignore" showed
// up in the desktop app as if it were theirs).
func isEngineInternal(name string) bool {
	return name == stFolderMarker || name == versionsDirName ||
		name == ".stignore" || strings.HasPrefix(name, ".syncthing.")
}

// buildFolderTree walks absRoot's real filesystem contents — split out from
// FolderTree as a pure function so it's unit-testable against a plain temp
// directory, with no Syncthing engine involved.
func buildFolderTree(absRoot string, rules ignoreRuleSet) (*FolderTree, error) {
	root := &FolderTree{Name: filepath.Base(absRoot), Path: "/", IsDir: true}
	if err := fillFolderTreeChildren(root, absRoot, "", rules); err != nil {
		return nil, err
	}
	return root, nil
}

// fillFolderTreeChildren populates node.Entries from the real directory at
// absPath, whose folder-root-relative path is relPath ("" for the root).
// Each path is matched on its own: an ignored directory already carries its
// contents, because every pattern also compiles as "pattern/**" (see
// compileIgnoreRules) — and inheriting "ignored" from the parent instead
// would bury a "!" line that re-includes one file inside it.
func fillFolderTreeChildren(
	node *FolderTree,
	absPath, relPath string,
	rules ignoreRuleSet,
) error {
	entries, err := os.ReadDir(absPath)
	if err != nil {
		return err
	}
	sort.Slice(entries, func(i, j int) bool { return entries[i].Name() < entries[j].Name() })

	for _, entry := range entries {
		name := entry.Name()
		if isEngineInternal(name) {
			continue
		}

		childRel := name
		if relPath != "" {
			childRel = path.Join(relPath, name)
		}
		ignored := rules.Matches(childRel)

		info, err := entry.Info()
		if err != nil {
			return err
		}
		child := &FolderTree{
			Name:    name,
			Path:    "/" + childRel,
			IsDir:   entry.IsDir(),
			Ignored: ignored,
		}
		if entry.IsDir() {
			if err := fillFolderTreeChildren(
				child,
				filepath.Join(absPath, name),
				childRel,
				rules,
			); err != nil {
				return err
			}
		} else {
			child.Size = info.Size()
			modTime := info.ModTime()
			child.Modified = &modTime
		}
		node.Entries = append(node.Entries, child)
	}
	return nil
}

// IgnoredIn lists the names directly inside dir (folder-relative, "/"
// separated, "" for the folder itself) that the folder's ignore rules keep
// out of sync — for the file listing to mark those rows, so a folder never
// reads "Em dia" while its files silently stay behind.
func (s *Service) IgnoredIn(ctx context.Context, ownerUserID uint, id, dir string) ([]string, error) {
	folder, err := s.GetFolder(ownerUserID, id)
	if err != nil {
		return nil, err
	}
	absRoot, err := s.resolveScopedPath(ownerUserID, folder.PathRelative)
	if err != nil {
		return nil, err
	}
	rel := strings.Trim(path.Clean("/"+dir), "/")
	absDir := filepath.Join(absRoot, filepath.FromSlash(rel))
	if absDir != absRoot && !strings.HasPrefix(absDir, absRoot+string(filepath.Separator)) {
		return nil, ErrPathEscapesScope
	}
	patterns, err := s.ListIgnorePatterns(ctx, ownerUserID, id)
	if err != nil {
		return nil, err
	}
	rules, err := compileIgnoreRules(patterns)
	if err != nil {
		return nil, err
	}
	return ignoredNamesIn(absDir, rel, rules)
}

// ignoredNamesIn is IgnoredIn's filesystem part, testable without an engine.
func ignoredNamesIn(absDir, rel string, rules ignoreRuleSet) ([]string, error) {
	entries, err := os.ReadDir(absDir)
	if err != nil {
		return nil, err
	}
	names := []string{}
	for _, entry := range entries {
		name := entry.Name()
		if isEngineInternal(name) {
			continue
		}
		childRel := name
		if rel != "" {
			childRel = rel + "/" + name
		}
		if rules.Matches(childRel) {
			names = append(names, name)
		}
	}
	return names, nil
}
