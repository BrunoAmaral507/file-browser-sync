package sync

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"syscall"
	"time"
)

// versionsDirName matches Syncthing's own "simple" versioner internal path
// (lib/versioner/util.go's DefaultPath, ".stversions") — never scanned or
// indexed by Syncthing itself (see the "internals" list in
// lib/fs/filesystem.go), so a version placed here manually is invisible to
// sync but fully compatible with the existing GET/POST /rest/folder/versions
// REST calls this package already makes via ListVersions/RestoreVersion: both
// walk the filesystem on demand rather than relying on a pre-built index.
const versionsDirName = ".stversions"

// versionTimeFormat matches Syncthing's lib/versioner.TimeFormat exactly —
// the naming convention its own restore logic expects.
const versionTimeFormat = "20060102-150405"

// ErrArchiveFailed indicates a destructive write could not be safely
// versioned before being applied, and was therefore blocked. See
// ArchiveBeforeWrite for why this fails safe rather than open.
var ErrArchiveFailed = errors.New("sync: failed to archive previous version before write")

// ArchiveBeforeWrite versions pathRelative (relative to ownerUserID's Scope,
// the same namespace the HTTP resource handlers already use) before a caller
// applies a destructive write (delete or overwrite) to it, if and only if
// pathRelative falls inside one of the owner's SyncFolders. It replicates
// Syncthing's own "simple" versioner naming/move convention by hand, never
// importing Syncthing's versioner package (see CLAUDE.md), so a manually
// archived version is indistinguishable — to the existing REST-backed
// ListVersions/RestoreVersion — from one Syncthing itself created.
//
// A no-op when pathRelative is outside every registered SyncFolder (the
// common case — most writes aren't inside a synced folder). A paused folder is
// archived like any other: pausing stops the sync, not the web, and a delete
// there must still reach the Lixeira.
//
// Fails safe: if archiving cannot complete (e.g. disk full, permission
// denied), it returns an error wrapping ErrArchiveFailed and the caller must
// not apply the destructive write. This mirrors Syncthing's own behavior —
// lib/model/folder_sendrecv.go never applies a pull it could not first
// archive — rather than silently losing the versioning guarantee in exactly
// the case a user turned it on for.
//
// A nil receiver is a no-op — every HTTP write handler that can reach a
// destructive write always has a *Service to call this on in production, but
// tests exercising unrelated behavior for those same handlers construct them
// without one, the same way most files aren't inside any SyncFolder at all.
func (s *Service) ArchiveBeforeWrite(ownerUserID uint, pathRelative string, isDir bool) error {
	if s == nil {
		return nil
	}

	folder, relInFolder, err := s.ResolveSyncedPath(ownerUserID, pathRelative)
	if err != nil {
		return err
	}
	if folder == nil {
		return nil
	}

	folderAbsRoot, err := s.resolveScopedPath(folder.OwnerUserID, folder.PathRelative)
	if err != nil {
		return err
	}

	policy := s.EffectivePolicy(folder.OwnerUserID)
	keep := policy.KeepPerFile

	var archiveErr error
	if isDir {
		archiveErr = archiveTree(folderAbsRoot, relInFolder, keep)
	} else {
		archiveErr = archiveOneFile(folderAbsRoot, relInFolder, keep)
	}
	if archiveErr != nil {
		return fmt.Errorf("%w: %v", ErrArchiveFailed, archiveErr)
	}
	// Per-file count is enforced above; the rest of the policy (age,
	// totals) needs a look across all of the owner's versions.
	if policy.HasTotalLimits() {
		s.schedulePrune(folder.OwnerUserID)
	}
	return nil
}

// KeepsVersionInQuota reports whether overwriting pathRelative keeps the
// replaced content as an old version that counts in ownerUserID's quota —
// then the overwrite needs room for the whole new file, not only for the
// size difference (the old content stays, as a version). A nil receiver
// (no sync) never keeps one.
func (s *Service) KeepsVersionInQuota(ownerUserID uint, pathRelative string) bool {
	if s == nil {
		return false
	}
	folder, _, err := s.ResolveSyncedPath(ownerUserID, pathRelative)
	if err != nil || folder == nil {
		return false
	}
	return s.EffectivePolicy(ownerUserID).CountsTowardQuota
}

// archiveOneFile moves folderAbsRoot/relPath into
// folderAbsRoot/.stversions/relPath~<timestamp><ext>, preserving the
// directory structure and original mtime, then prunes versions of this same
// file beyond keep. Mirrors lib/versioner/simple.go's Archive plus util.go's
// archiveFile/TagFilename (reimplemented independently, not imported — see
// package doc on ArchiveBeforeWrite). A no-op if relPath no longer exists,
// matching the original archiveFile's own tolerance. Refuses (returns an
// error rather than silently skipping) a symlink, matching the original's
// own refusal to archive one.
func archiveOneFile(folderAbsRoot, relPath string, keep int) error {
	return archiveOneFileAs(folderAbsRoot, relPath, relPath, keep)
}

// archiveOneFileAs is archiveOneFile with the source file and the file it is
// recorded as a version of split apart: srcRel is moved into .stversions
// under versionOfRel's name, so it shows up (and can be restored) as an old
// version of versionOfRel. Used to keep a discarded ".sync-conflict-…" copy
// as a version of the original file it conflicted with.
func archiveOneFileAs(folderAbsRoot, srcRel, versionOfRel string, keep int) error {
	relPath := versionOfRel
	src := filepath.Join(folderAbsRoot, srcRel)

	info, err := os.Lstat(src)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err != nil {
		return err
	}
	if info.Mode()&os.ModeSymlink != 0 {
		return fmt.Errorf("refusing to archive symlink %s", srcRel)
	}
	if info.IsDir() {
		return fmt.Errorf("archiveOneFile called on a directory: %s", srcRel)
	}

	versionsRoot := filepath.Join(folderAbsRoot, versionsDirName)
	dstDir := filepath.Join(versionsRoot, filepath.Dir(relPath))
	if err := os.MkdirAll(dstDir, 0o755); err != nil {
		return err
	}

	ext := filepath.Ext(relPath)
	base := strings.TrimSuffix(filepath.Base(relPath), ext)
	tagged := fmt.Sprintf("%s~%s%s", base, time.Now().Format(versionTimeFormat), ext)
	dst := filepath.Join(dstDir, tagged)

	if err := moveFile(src, dst); err != nil {
		return err
	}
	if err := os.Chtimes(dst, info.ModTime(), info.ModTime()); err != nil {
		return err
	}

	return cleanVersions(versionsRoot, relPath, keep)
}

// moveFile is os.Rename that also works between disks: another one may be
// mounted inside the user's files, away from their .stversions. The source
// goes only once the copy is whole.
func moveFile(src, dst string) error {
	err := os.Rename(src, dst)
	if !errors.Is(err, syscall.EXDEV) {
		return err
	}
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	info, err := in.Stat()
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(dst), ".syncthing.*.fbupload.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name()) // gone already when all went well
	_, err = io.Copy(tmp, in)
	if err == nil {
		err = tmp.Sync()
	}
	if closeErr := tmp.Close(); err == nil {
		err = closeErr
	}
	if err == nil {
		err = os.Chmod(tmp.Name(), info.Mode().Perm())
	}
	if err == nil {
		err = os.Chtimes(tmp.Name(), info.ModTime(), info.ModTime())
	}
	if err == nil {
		err = os.Rename(tmp.Name(), dst)
	}
	if err != nil {
		return err
	}
	return os.Remove(src)
}

// adoptNestedVersions moves every kept version under folderAbsRoot/nestedRel
// (a "<dir>/.stversions" of a folder that was synced) to
// folderAbsRoot/.stversions/<dir>/…, keeping each tagged name — so
// "<dir>/.stversions/a/nota~T.txt" becomes an old version of "<dir>/a/nota.txt"
// taken at T. Symlinks are left behind (never followed or archived).
func adoptNestedVersions(folderAbsRoot, nestedRel string) error {
	src := filepath.Join(folderAbsRoot, nestedRel)
	dst := filepath.Join(folderAbsRoot, versionsDirName, filepath.Dir(nestedRel))
	return filepath.WalkDir(src, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			if errors.Is(err, fs.ErrNotExist) {
				return nil
			}
			return err
		}
		if d.IsDir() || d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		sub, err := filepath.Rel(src, p)
		if err != nil {
			return err
		}
		target := filepath.Join(dst, sub)
		if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
			return err
		}
		return moveFile(p, target)
	})
}

// cleanVersions removes the oldest versions of relPath beyond keep, mirroring
// lib/versioner/simple.go's cleanVersions per-file retention policy.
func cleanVersions(versionsRoot, relPath string, keep int) error {
	dir := filepath.Join(versionsRoot, filepath.Dir(relPath))
	base := filepath.Base(relPath)

	entries, err := os.ReadDir(dir)
	if err != nil {
		return err
	}

	var versions []string
	for _, e := range entries {
		if e.IsDir() {
			continue
		}
		name := e.Name()
		// The parsed name, not a prefix: "README~" also starts README.md's.
		if original, _, ok := parseVersionName(name); ok && original == base {
			versions = append(versions, name)
		}
	}
	// versionTimeFormat sorts lexically in the same order as chronologically.
	sort.Strings(versions)

	if len(versions) <= keep {
		return nil
	}
	for _, old := range versions[:len(versions)-keep] {
		if err := os.Remove(filepath.Join(dir, old)); err != nil {
			return err
		}
	}
	return nil
}

// archiveTree walks folderAbsRoot/relPath (a directory) and archives every
// regular file found via archiveOneFile, skipping symlinks (never followed or
// archived), then removes any directory left empty by the walk. Mirrors
// Syncthing's own per-file (never per-directory) archiving semantics — see
// the "Directories aren't archived and need special treatment" comment in
// lib/model/folder_sendrecv.go. Does not remove relPath itself — the caller
// remains free to RemoveAll it afterward.
func archiveTree(folderAbsRoot, relPath string, keep int) error {
	root := filepath.Join(folderAbsRoot, relPath)
	versionsPrefix := versionsDirName + string(filepath.Separator)

	var dirs []string
	err := filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			if errors.Is(err, fs.ErrNotExist) {
				return nil
			}
			return err
		}

		rel, relErr := filepath.Rel(folderAbsRoot, p)
		if relErr != nil {
			return relErr
		}
		if rel == versionsDirName || strings.HasPrefix(rel, versionsPrefix) {
			return filepath.SkipDir
		}
		// A folder that was synced keeps its own old versions in a nested
		// .stversions. Carried into this root's .stversions under the
		// folder's path, they stay old versions of the same files, with
		// their own dates — not "nota~20261020-204835.txt" turning up in
		// the Lixeira as a deleted file of its own.
		if d.IsDir() && d.Name() == versionsDirName {
			if err := adoptNestedVersions(folderAbsRoot, rel); err != nil {
				return err
			}
			return filepath.SkipDir
		}
		// Syncthing's folder marker: nothing of the user's to keep.
		if d.Name() == ".stfolder" {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}

		if d.IsDir() {
			dirs = append(dirs, p)
			return nil
		}
		if d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		return archiveOneFile(folderAbsRoot, rel, keep)
	})
	if err != nil {
		return err
	}

	// Remove directories bottom-up (deepest first — a longer path is always
	// lexically greater than the parent path that prefixes it) so a parent
	// only disappears once everything archived out of it is gone.
	sort.Sort(sort.Reverse(sort.StringSlice(dirs)))
	for _, d := range dirs {
		if d == root {
			continue
		}
		// A directory that still holds something we deliberately skipped
		// (e.g. a symlink) fails with ErrNotEmpty — leave it in place rather
		// than treating that as an archiving failure.
		_ = os.Remove(d)
	}
	return nil
}
