package sync

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"time"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/retention"
)

// VersionPruneInterval is how often RunVersionPruner enforces every user's
// retention policy. Versions also get pruned right after each archive and
// after a policy change; this pass catches what Syncthing archives on its
// own (a change pulled from another device) and age limits that expire with
// nobody writing anything.
const VersionPruneInterval = time.Hour

// versionFile is one retained old version found in a folder's .stversions.
type versionFile struct {
	folder *SyncFolder
	// abs is the version file's absolute path.
	abs string
	// versionOf is the file it is a version of, relative to the folder root
	// with forward slashes — the same key ListVersions uses.
	versionOf string
	taken     time.Time
	size      int64
}

// parseVersionName splits a version file name ("relatorio~20261017-134407.txt")
// into the original name ("relatorio.txt") and when the version was taken,
// following Syncthing's TagFilename convention (the tag sits before the last
// extension). The tag is read in the server's local time, the zone it was
// written in (see archiveOneFileAs and Syncthing's own versioner).
func parseVersionName(name string) (string, time.Time, bool) {
	const tagLen = len(versionTimeFormat)
	for i := strings.LastIndex(name, "~"); i >= 0; i = strings.LastIndex(name[:i], "~") {
		if len(name) < i+1+tagLen {
			continue
		}
		taken, err := time.ParseInLocation(versionTimeFormat, name[i+1:i+1+tagLen], time.Local)
		if err != nil {
			continue
		}
		return name[:i] + name[i+1+tagLen:], taken, true
	}
	return "", time.Time{}, false
}

// planPrune decides which versions a policy removes, always the oldest
// first: past MaxAgeDays; beyond KeepPerFile of the same file; then until
// MaxTotalFiles and MaxTotalBytes hold across everything left.
func planPrune(all []versionFile, p retention.Policy, now time.Time) []versionFile {
	p = p.Normalized()
	vs := append([]versionFile(nil), all...)
	sort.SliceStable(vs, func(i, j int) bool { return vs[i].taken.Before(vs[j].taken) })

	removed := make([]bool, len(vs))
	var out []versionFile
	drop := func(i int) {
		if !removed[i] {
			removed[i] = true
			out = append(out, vs[i])
		}
	}

	if p.MaxAgeDays > 0 {
		cutoff := now.Add(-time.Duration(p.MaxAgeDays) * 24 * time.Hour)
		for i, v := range vs {
			if v.taken.Before(cutoff) {
				drop(i)
			}
		}
	}

	// Per file: count each file's versions newest-first and drop the rest.
	seen := map[string]int{}
	for i := len(vs) - 1; i >= 0; i-- {
		if removed[i] {
			continue
		}
		key := vs[i].folder.ID + "\x00" + vs[i].versionOf
		seen[key]++
		if seen[key] > p.KeepPerFile {
			drop(i)
		}
	}

	if p.MaxTotalFiles > 0 {
		left := 0
		for i := range vs {
			if !removed[i] {
				left++
			}
		}
		for i := 0; i < len(vs) && left > p.MaxTotalFiles; i++ {
			if !removed[i] {
				drop(i)
				left--
			}
		}
	}

	if p.MaxTotalBytes > 0 {
		var total uint64
		for i, v := range vs {
			if !removed[i] {
				total += uint64(v.size)
			}
		}
		for i := 0; i < len(vs) && total > p.MaxTotalBytes; i++ {
			if !removed[i] {
				drop(i)
				total -= uint64(vs[i].size)
			}
		}
	}
	return out
}

// collectVersions lists every retained version in ownerUserID's folders.
// One whose .stfolder marker is gone (disk unmounted) is skipped: nothing is
// ever deleted from a disk that may not be the one the versions belong to.
// Paused folders are listed (what was deleted there is in the Lixeira), but
// PruneVersions leaves them alone.
func (s *Service) collectVersions(ownerUserID uint) ([]versionFile, map[string]string, error) {
	folders, err := s.storage.ForUser(ownerUserID).ListFolders()
	if err != nil {
		return nil, nil, err
	}
	roots := map[string]string{}
	var out []versionFile
	for _, folder := range folders {
		root, err := s.resolveScopedPath(ownerUserID, folder.PathRelative)
		if err != nil || !FolderMarkerPresent(root) {
			continue
		}
		roots[folder.ID] = root
		if out, err = walkVersions(folder, root, out); err != nil {
			return nil, nil, err
		}
	}
	// What was deleted outside any synced folder (TrashBeforeDelete).
	if root := s.homeVersionsRoot(ownerUserID, folders); root != "" {
		roots[HomeFolderID] = root
		if out, err = walkVersions(homeFolder(ownerUserID), root, out); err != nil {
			return nil, nil, err
		}
	}
	return out, roots, nil
}

// walkVersions appends every version kept in root/.stversions to out.
func walkVersions(folder *SyncFolder, root string, out []versionFile) ([]versionFile, error) {
	versionsRoot := filepath.Join(root, versionsDirName)
	err := filepath.WalkDir(versionsRoot, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			if errors.Is(err, fs.ErrNotExist) {
				return nil
			}
			return err
		}
		if d.IsDir() || d.Type()&os.ModeSymlink != 0 {
			return nil
		}
		original, taken, ok := parseVersionName(d.Name())
		if !ok {
			return nil
		}
		info, err := d.Info()
		if err != nil {
			return nil
		}
		relDir, err := filepath.Rel(versionsRoot, filepath.Dir(p))
		if err != nil {
			return nil
		}
		out = append(out, versionFile{
			folder:    folder,
			abs:       p,
			versionOf: filepath.ToSlash(filepath.Join(relDir, original)),
			taken:     taken,
			size:      info.Size(),
		})
		return nil
	})
	if err != nil {
		return nil, fmt.Errorf("listing versions of %s: %w", folderTarget(folder), err)
	}
	return out, nil
}

// removeVersionFiles deletes the given version files, then any directory
// inside .stversions they leave empty.
func removeVersionFiles(vs []versionFile, roots map[string]string) (int, int64) {
	var count int
	var bytes int64
	dirs := map[string]string{}
	for _, v := range vs {
		if err := os.Remove(v.abs); err != nil && !errors.Is(err, fs.ErrNotExist) {
			log.Printf("sync versions: removing %s: %v", v.abs, err)
			continue
		}
		count++
		bytes += v.size
		dirs[filepath.Dir(v.abs)] = filepath.Join(roots[v.folder.ID], versionsDirName)
	}
	for dir, versionsRoot := range dirs {
		for d := dir; d != versionsRoot && strings.HasPrefix(d, versionsRoot); d = filepath.Dir(d) {
			if os.Remove(d) != nil {
				break // not empty (or gone): stop climbing
			}
		}
	}
	return count, bytes
}

// PruneVersions enforces ownerUserID's retention policy on their folders'
// old versions now, and records what it removed in the audit log.
func (s *Service) PruneVersions(ownerUserID uint) error {
	s.pruneMu.Lock()
	defer s.pruneMu.Unlock()

	all, roots, err := s.collectVersions(ownerUserID)
	if err != nil {
		return err
	}
	all = slices.DeleteFunc(all, func(v versionFile) bool { return v.folder.Paused })
	plan := planPrune(all, s.pruneLimits(ownerUserID), time.Now())
	if len(plan) == 0 {
		return nil
	}
	count, bytes := removeVersionFiles(plan, roots)
	if count > 0 {
		quota.Invalidate(ownerUserID)
		s.quotaFreed()
		s.recordAudit(&AuditEntry{
			OwnerUserID: ownerUserID,
			Action:      AuditVersionPrune,
			Target:      "versões antigas",
			Detail:      fmt.Sprintf("removed=%d bytes=%d", count, bytes),
		})
	}
	return nil
}

// pruneLimits is the owner's policy with its share-of-quota cap turned into
// bytes for their current quota (retention.Policy.ForQuota).
func (s *Service) pruneLimits(ownerUserID uint) retention.Policy {
	policy := s.EffectivePolicy(ownerUserID)
	if policy.MaxQuotaPercent == 0 {
		return policy
	}
	owner, err := s.users.Get(s.serverRoot, s.followExternalSymlinks, ownerUserID)
	if err != nil {
		return policy
	}
	return policy.ForQuota(owner.QuotaBytes)
}

// schedulePrune runs PruneVersions for ownerUserID in the background, for
// callers (an archive, a policy change) that must not wait for it.
func (s *Service) schedulePrune(ownerUserID uint) {
	go func() {
		if err := s.PruneVersions(ownerUserID); err != nil {
			log.Printf("sync versions: pruning for user %d: %v", ownerUserID, err)
		}
	}()
}

// PruneAllVersions runs PruneVersions for every user.
func (s *Service) PruneAllVersions() {
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		log.Printf("sync versions: listing users: %v", err)
		return
	}
	for _, owner := range owners {
		if err := s.PruneVersions(owner.ID); err != nil {
			log.Printf("sync versions: pruning for user %d: %v", owner.ID, err)
		}
	}
}

// RunVersionPruner enforces every user's retention policy each interval
// until ctx is done.
func (s *Service) RunVersionPruner(ctx context.Context, interval time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		s.PruneAllVersions()
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// ApplyRetention pushes the current policy to Syncthing for every folder of
// ownerUserID (or of every user when all is true) and prunes right away —
// called after an admin changes the instance default or a user's override.
func (s *Service) ApplyRetention(ctx context.Context, ownerUserID uint, all bool) {
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		log.Printf("sync versions: listing users: %v", err)
		return
	}
	for _, owner := range owners {
		if !all && owner.ID != ownerUserID {
			continue
		}
		policy := s.EffectivePolicy(owner.ID)
		scoped := s.storage.ForUser(owner.ID)
		folders, err := scoped.ListFolders()
		if err != nil {
			continue
		}
		for _, folder := range folders {
			if err := s.st.setFolderSyncSettings(ctx, folder.STFolderID, policy, folder.MaxConflicts, folder.IgnoreDelete); err != nil {
				log.Printf("sync versions: applying retention to %s: %v", folderTarget(folder), err)
				continue
			}
			if folder.VersionsToKeep != policy.KeepPerFile {
				_ = scoped.UpdateFolder(folder, func(f *SyncFolder) { f.VersionsToKeep = policy.KeepPerFile })
			}
		}
		if err := s.PruneVersions(owner.ID); err != nil {
			log.Printf("sync versions: pruning for user %d: %v", owner.ID, err)
		}
	}
}

// VersionUsage is what a user's old versions occupy, for the "Versões
// antigas" and "Lixeira" screens.
type VersionUsage struct {
	Policy       retention.Policy `json:"policy"`
	Versions     int              `json:"versions"`
	Bytes        int64            `json:"bytes"`
	DeletedFiles int              `json:"deletedFiles"`
	// DeletedBytes is the Lixeira's share of Bytes: every kept version of
	// files that no longer exist — what emptying it would free.
	DeletedBytes int64 `json:"deletedBytes"`
	// HasQuota: whether the owner has a quota at all — without one, "they
	// count (or not) toward your quota" means nothing, and the clients
	// leave that sentence out.
	HasQuota bool `json:"hasQuota"`
}

// TrashItem is a deleted file still kept among the old versions — what the
// "Lixeira" lists.
type TrashItem struct {
	FolderID    string    `json:"folderId"`
	FolderLabel string    `json:"folderLabel"`
	Path        string    `json:"path"`
	Versions    int       `json:"versions"`
	LatestTaken time.Time `json:"latestTaken"`
	LatestSize  int64     `json:"latestSize"`
	// Bytes counts all of its kept versions, not just the latest.
	Bytes int64 `json:"bytes"`
}

// trashOf groups versions of files that no longer exist in their folder.
func trashOf(all []versionFile, roots map[string]string) []*TrashItem {
	byKey := map[string]*TrashItem{}
	var items []*TrashItem
	for _, v := range all {
		root := roots[v.folder.ID]
		if _, err := os.Lstat(filepath.Join(root, filepath.FromSlash(v.versionOf))); !errors.Is(err, fs.ErrNotExist) {
			continue // still there: an old version, not a deleted file
		}
		key := v.folder.ID + "\x00" + v.versionOf
		item := byKey[key]
		if item == nil {
			label := v.folder.Label
			if label == "" {
				label = v.folder.PathRelative
			}
			item = &TrashItem{FolderID: v.folder.ID, FolderLabel: label, Path: v.versionOf}
			byKey[key] = item
			items = append(items, item)
		}
		item.Versions++
		item.Bytes += v.size
		if v.taken.After(item.LatestTaken) {
			item.LatestTaken = v.taken
			item.LatestSize = v.size
		}
	}
	sort.Slice(items, func(i, j int) bool { return items[i].LatestTaken.After(items[j].LatestTaken) })
	return items
}

// Usage reports ownerUserID's retention policy and what their versions use.
func (s *Service) Usage(ownerUserID uint) (*VersionUsage, error) {
	all, roots, err := s.collectVersions(ownerUserID)
	if err != nil {
		return nil, err
	}
	u := &VersionUsage{Policy: s.EffectivePolicy(ownerUserID), Versions: len(all)}
	if owner, err := s.users.Get(s.serverRoot, s.followExternalSymlinks, ownerUserID); err == nil {
		u.HasQuota = owner.QuotaBytes > 0
	}
	for _, v := range all {
		u.Bytes += v.size
	}
	trash := trashOf(all, roots)
	u.DeletedFiles = len(trash)
	for _, item := range trash {
		u.DeletedBytes += item.Bytes
	}
	return u, nil
}

// ListTrash returns ownerUserID's deleted files still kept among the old
// versions, most recently deleted first.
func (s *Service) ListTrash(ownerUserID uint) ([]*TrashItem, error) {
	all, roots, err := s.collectVersions(ownerUserID)
	if err != nil {
		return nil, err
	}
	return trashOf(all, roots), nil
}

// PurgeVersions permanently deletes every kept version of path in folderID.
// path is matched against what was found on disk, never joined into a
// filesystem path, so it cannot reach outside .stversions.
// OpenVersion opens the kept version of path (relative to folderID's root,
// as ListVersions/ListTrash return it) taken at versionTime, for download —
// so an old version can be checked before restoring it. Like PurgeVersions
// it only ever opens a file collectVersions found on disk; the request never
// becomes a path. The caller closes the file.
func (s *Service) OpenVersion(ownerUserID uint, folderID, path string, versionTime time.Time) (*os.File, os.FileInfo, error) {
	s.pruneMu.Lock()
	defer s.pruneMu.Unlock()

	if folderID != HomeFolderID {
		if _, err := s.GetFolder(ownerUserID, folderID); err != nil {
			return nil, nil, err
		}
	}
	all, _, err := s.collectVersions(ownerUserID)
	if err != nil {
		return nil, nil, err
	}
	want := versionTime.In(time.Local).Format(versionTimeFormat)
	for _, v := range all {
		if v.folder.ID == folderID && v.versionOf == path && v.taken.Format(versionTimeFormat) == want {
			f, err := os.Open(v.abs)
			if err != nil {
				return nil, nil, err
			}
			info, err := f.Stat()
			if err != nil {
				f.Close()
				return nil, nil, err
			}
			return f, info, nil
		}
	}
	return nil, nil, fberrors.ErrNotExist
}

func (s *Service) PurgeVersions(ownerUserID uint, folderID, path string) error {
	s.pruneMu.Lock()
	defer s.pruneMu.Unlock()

	folder := homeFolder(ownerUserID)
	if folderID != HomeFolderID {
		var err error
		if folder, err = s.GetFolder(ownerUserID, folderID); err != nil {
			return err
		}
	}
	all, roots, err := s.collectVersions(ownerUserID)
	if err != nil {
		return err
	}
	var victims []versionFile
	for _, v := range all {
		if v.folder.ID == folder.ID && v.versionOf == path {
			victims = append(victims, v)
		}
	}
	if len(victims) == 0 {
		return fberrors.ErrNotExist
	}
	count, bytes := removeVersionFiles(victims, roots)
	quota.Invalidate(ownerUserID)
	s.quotaFreed()
	s.audit(ownerUserID, AuditVersionPurge, folderTarget(folder),
		fmt.Sprintf("%s removed=%d bytes=%d", path, count, bytes))
	return nil
}

// EmptyTrash permanently deletes every version of every deleted file of
// ownerUserID — old versions of files that still exist stay.
func (s *Service) EmptyTrash(ownerUserID uint) (int, error) {
	s.pruneMu.Lock()
	defer s.pruneMu.Unlock()

	all, roots, err := s.collectVersions(ownerUserID)
	if err != nil {
		return 0, err
	}
	deleted := map[string]bool{}
	for _, item := range trashOf(all, roots) {
		deleted[item.FolderID+"\x00"+item.Path] = true
	}
	var victims []versionFile
	for _, v := range all {
		if deleted[v.folder.ID+"\x00"+v.versionOf] {
			victims = append(victims, v)
		}
	}
	if len(victims) == 0 {
		return 0, nil
	}
	count, bytes := removeVersionFiles(victims, roots)
	quota.Invalidate(ownerUserID)
	s.quotaFreed()
	s.audit(ownerUserID, AuditTrashEmpty, "lixeira",
		fmt.Sprintf("files=%d removed=%d bytes=%d", len(deleted), count, bytes))
	return len(deleted), nil
}
