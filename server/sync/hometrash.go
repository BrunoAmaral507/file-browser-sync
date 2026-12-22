package sync

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
)

// HomeFolderID stands for the user's own files outside any synced folder.
// What they delete there goes to their scope root's .stversions — the same
// convention synced folders use — so the Lixeira, the retention limits and
// "Apagar de vez" cover it without a second store (see
// docs/decisoes/versoes-e-lixeira.md). Never a real SyncFolder ID (those are
// random hex).
const HomeFolderID = "home"

// homeFolderLabel is how the Lixeira names files that came from outside any
// synced folder.
const homeFolderLabel = "Meus arquivos"

// insideVersions reports whether pathRelative is, or is inside, a
// .stversions directory — deleting from there is deleting a kept version,
// which must not be archived again.
func insideVersions(pathRelative string) bool {
	for _, part := range strings.Split(filepath.ToSlash(pathRelative), "/") {
		if part == versionsDirName {
			return true
		}
	}
	return false
}

// TrashBeforeDelete keeps what ownerUserID is about to delete so it can be
// restored from the Lixeira: inside a synced folder through
// ArchiveBeforeWrite (Syncthing's own .stversions there); anywhere else in
// their files, in their scope root's .stversions. Like ArchiveBeforeWrite it
// fails safe — an error means the delete must not happen.
//
// A nil receiver (no sync configured) keeps the old behavior: nothing kept.
func (s *Service) TrashBeforeDelete(ownerUserID uint, pathRelative string, isDir bool) error {
	if s == nil || insideVersions(pathRelative) {
		return nil
	}
	folder, _, err := s.ResolveSyncedPath(ownerUserID, pathRelative)
	if err != nil {
		return err
	}
	if folder != nil {
		return s.ArchiveBeforeWrite(ownerUserID, pathRelative, isDir)
	}

	root, err := s.resolveScopedPath(ownerUserID, "/")
	if err != nil {
		return err
	}
	rel := strings.Trim(filepath.ToSlash(filepath.Clean("/"+pathRelative)), "/")
	if rel == "" {
		return nil // the scope root itself is never deleted as a whole
	}

	policy := s.EffectivePolicy(ownerUserID)
	var archiveErr error
	if isDir {
		archiveErr = archiveTree(root, filepath.FromSlash(rel), policy.KeepPerFile)
	} else {
		archiveErr = archiveOneFile(root, filepath.FromSlash(rel), policy.KeepPerFile)
	}
	if archiveErr != nil {
		return fmt.Errorf("%w: %v", ErrArchiveFailed, archiveErr)
	}
	if policy.HasTotalLimits() {
		s.schedulePrune(ownerUserID)
	}
	return nil
}

// homeFolder is the stand-in SyncFolder for the user's files outside any
// synced folder, as collectVersions and the Lixeira see them.
func homeFolder(ownerUserID uint) *SyncFolder {
	return &SyncFolder{ID: HomeFolderID, OwnerUserID: ownerUserID, Label: homeFolderLabel}
}

// restoreVersionOnDisk puts back the version of path (relative to folderID's
// root) taken at versionTime without Syncthing: for what was deleted outside
// any synced folder (HomeFolderID) and for a paused folder, which Syncthing
// does not serve. Whatever is at path now is archived first, so
// a restore never loses anything — the same promise Syncthing's restore
// makes for synced folders.
func (s *Service) restoreVersionOnDisk(ownerUserID uint, folderID, path string, versionTime time.Time) error {
	s.pruneMu.Lock()
	defer s.pruneMu.Unlock()

	all, roots, err := s.collectVersions(ownerUserID)
	if err != nil {
		return err
	}
	want := versionTime.In(time.Local).Format(versionTimeFormat)
	var found *versionFile
	for i, v := range all {
		if v.folder.ID == folderID && v.versionOf == path && v.taken.Format(versionTimeFormat) == want {
			found = &all[i]
			break
		}
	}
	if found == nil {
		return fberrors.ErrNotExist
	}

	if folderID == HomeFolderID {
		if err := s.RefuseFormerPath(ownerUserID, path); err != nil {
			return err
		}
	}
	root := roots[folderID]
	policy := s.EffectivePolicy(ownerUserID)
	// +1: the version being restored is still among them and must not be the
	// one dropped; it leaves right after.
	if err := archiveOneFile(root, filepath.FromSlash(path), policy.KeepPerFile+1); err != nil {
		return fmt.Errorf("%w: %v", ErrArchiveFailed, err)
	}
	dst := filepath.Join(root, filepath.FromSlash(path))
	if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
		return err
	}
	if err := moveFile(found.abs, dst); err != nil {
		return err
	}
	s.audit(ownerUserID, AuditVersionRestore, folderTarget(found.folder),
		path+" @ "+versionTime.UTC().Format(time.RFC3339))
	return nil
}

// homeVersionsRoot is ownerUserID's scope-root .stversions, or "" when a
// synced folder already sits at the scope root (its versions are that
// folder's, already collected) or the root cannot be resolved.
func (s *Service) homeVersionsRoot(ownerUserID uint, folders []*SyncFolder) string {
	for _, f := range folders {
		if strings.Trim(filepath.ToSlash(filepath.Clean("/"+f.PathRelative)), "/") == "" {
			return ""
		}
	}
	root, err := s.resolveScopedPath(ownerUserID, "/")
	if err != nil {
		return ""
	}
	if _, err := os.Stat(root); errors.Is(err, fs.ErrNotExist) {
		return ""
	}
	return root
}
