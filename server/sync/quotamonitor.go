package sync

import (
	"context"
	"errors"
	"fmt"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// What arrives through Syncthing does not pass the web's per-write quota
// check. It is checked file by file inside Syncthing instead, by our patch
// patches/syncthing/0002-per-file-incoming-quota.patch: the monitor writes
// into each receiving folder how much more it may pull in
// (setIncomingBudgets), and the puller skips only the file that does not
// fit. If the quota fills anyway — two folders of the same owner each get
// the whole remainder — the monitor still HOLDS the folders that bring
// data in, as the safety net it used to be the main road:
// Syncthing runs them send-only, which keeps sending the server's files to
// the devices and keeps receiving the devices' indexes, but applies none of
// their changes. The monitor then applies, by itself, the one kind of
// change that never needs room — deletions — so deleting on the computer
// still works (the deleted file goes to the Lixeira, like any delete), and
// what the device added or changed waits there until there is room again.

// PausedReasonQuotaFull marked a folder the first version of the quota
// monitor paused outright. Folders still carrying it are resumed and held
// instead (CheckQuotas).
const PausedReasonQuotaFull = "quota-exceeded"

// QuotaHoldInterval is the safety net for held folders: their devices'
// deletions are applied as soon as a device sends its index (see
// RunQuotaHold), and at least this often in case an event was missed.
const QuotaHoldInterval = time.Minute

// heldDeletionDelay is how long RunQuotaHold waits after a device's index
// update before applying it, so a burst of deletions goes in one pass.
const heldDeletionDelay = time.Second

// quotaResumeRatio is how far below the quota usage must fall before a held
// folder is let go: letting go the moment one byte is free would let the
// device fill it again and hold the folder every minute.
const quotaResumeRatio = 0.98

// receives reports whether a folder in mode m brings data into the server
// (and so into the quota). A folder the server only sends from adds
// nothing and is never held.
func receives(m Mode) bool { return m != ModeSendOnly }

// sweepUsageMaxAge is how old a usage figure the periodic sweep accepts.
// Computing one walks the owner's whole tree, so asking for a fresh figure
// on a loop that ticks every minute re-walked every quota'd disk every
// minute — on external disks that also serve Samba, the machine never went
// quiet. The sweep is only the safety net: the budget is refreshed on the
// index event (refreshIncomingBudget) and letting go happens on
// quotaFreed, both with a fresh figure.
const sweepUsageMaxAge = 5 * time.Minute

// quotaUsage is the owner's used bytes against their quota (0 = none).
// maxAge says how stale a figure the caller accepts (see UsageWithin).
func quotaUsage(owner *users.User, maxAge time.Duration) (used, limit uint64, err error) {
	if owner.QuotaBytes == 0 {
		return 0, 0, nil
	}
	used, err = quota.UsageWithin(owner.ID, owner.Fs, maxAge)
	return used, owner.QuotaBytes, err
}

// CheckQuotas holds the receiving folders of every owner whose quota is
// full and lets them go once usage is back under quotaResumeRatio (or the
// quota was removed), with a usage figure recomputed now — for the moments
// that must be exact (space just freed, an admin just changed a policy).
func (s *Service) CheckQuotas(ctx context.Context) {
	s.checkQuotas(ctx, 0)
}

// SweepQuotas is CheckQuotas as the periodic safety net runs it: it accepts
// a usage figure up to sweepUsageMaxAge old rather than walking every
// quota'd user's whole tree on every tick. Run by RunDiskMonitor's loop,
// every DiskMonitorInterval.
func (s *Service) SweepQuotas(ctx context.Context) {
	s.checkQuotas(ctx, sweepUsageMaxAge)
}

func (s *Service) checkQuotas(ctx context.Context, maxAge time.Duration) {
	s.quotaMu.Lock()
	defer s.quotaMu.Unlock()
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		log.Printf("sync quota monitor: listing users: %v", err)
		return
	}
	for _, owner := range owners {
		used, limit, err := quotaUsage(owner, maxAge)
		if err != nil {
			log.Printf("sync quota monitor: usage of user %d: %v", owner.ID, err)
			continue
		}
		full := limit > 0 && used >= limit
		roomy := limit == 0 || float64(used) < float64(limit)*quotaResumeRatio

		scoped := s.storage.ForUser(owner.ID)
		folders, err := scoped.ListFolders()
		if err != nil {
			continue
		}
		for _, folder := range folders {
			// The first version paused instead of holding: undo that pause.
			if folder.Paused && folder.PausedReason == PausedReasonQuotaFull {
				if err := s.st.pauseFolder(ctx, folder.STFolderID, false); err != nil {
					log.Printf("sync quota monitor: resuming %s: %v", folder.STFolderID, err)
					continue
				}
				err := scoped.UpdateFolder(folder, func(f *SyncFolder) {
					f.Paused, f.PausedReason = false, ""
				})
				if err != nil {
					continue
				}
			}

			switch {
			case full && !folder.QuotaHeld && receives(folder.Mode):
				if err := s.st.setFolderType(ctx, folder.STFolderID, ModeSendOnly.syncthingType()); err != nil {
					log.Printf("sync quota monitor: holding %s: %v", folder.STFolderID, err)
					continue
				}
				if err := scoped.UpdateFolder(folder, func(f *SyncFolder) { f.QuotaHeld = true }); err != nil {
					continue
				}
				s.recordAudit(&AuditEntry{OwnerUserID: owner.ID, Action: AuditQuotaFull, Target: folderTarget(folder)})
				log.Printf("sync quota monitor: holding %q: user %d over quota", folder.PathRelative, owner.ID)

			case folder.QuotaHeld && roomy:
				if err := s.st.setFolderType(ctx, folder.STFolderID, folder.Mode.syncthingType()); err != nil {
					log.Printf("sync quota monitor: letting go %s: %v", folder.STFolderID, err)
					continue
				}
				if err := scoped.UpdateFolder(folder, func(f *SyncFolder) { f.QuotaHeld = false }); err != nil {
					continue
				}
				s.recordAudit(&AuditEntry{OwnerUserID: owner.ID, Action: AuditQuotaBack, Target: folderTarget(folder)})
				log.Printf("sync quota monitor: let go %q: user %d has room again", folder.PathRelative, owner.ID)
			}

			// Whatever happened above, Syncthing must run the folder as
			// recorded: a held/released type that didn't stick left a
			// folder send-only for good (it never received again).
			if !folder.Paused {
				want := folder.Mode.syncthingType()
				if folder.QuotaHeld {
					want = ModeSendOnly.syncthingType()
				}
				if got, err := s.st.folderType(ctx, folder.STFolderID); err == nil && got != "" && got != want {
					if err := s.st.setFolderType(ctx, folder.STFolderID, want); err != nil {
						log.Printf("sync quota monitor: correcting %s from %q to %q: %v", folder.STFolderID, got, want, err)
					} else {
						log.Printf("sync quota monitor: corrected %q: Syncthing ran it as %q, recorded %q", folder.PathRelative, got, want)
					}
				}
			}
		}

		s.setIncomingBudgets(ctx, folders, used, limit)
	}
}

// RunQuotaHold applies the devices' deletions to held folders until ctx is
// done: right after a device sends its index for one (RemoteIndexUpdated on
// the shared event feed — deleting on the computer reaches the server in
// about a second), and every interval as a safety net. It also re-checks
// the quotas as soon as space is freed (quotaFreed), so emptying the
// Lixeira lets the folders go in seconds, not at the next minute tick.
func (s *Service) RunQuotaHold(ctx context.Context, interval time.Duration) {
	events, unsubscribe := s.events.Subscribe()
	defer unsubscribe()
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	pending := map[string]bool{}
	var flush <-chan time.Time
	s.ApplyHeldDeletions(ctx)
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.ApplyHeldDeletions(ctx)
		case <-s.quotaKick:
			s.CheckQuotas(ctx)
		case ev := <-events:
			if ev.Type != "RemoteIndexUpdated" {
				continue
			}
			if id, ok := ev.FolderID(); ok {
				// A device announced changes: refresh what the folder may
				// still receive before the server fetches them. At once —
				// the pull starts right after the index.
				s.refreshIncomingBudget(ctx, id)
				pending[id] = true
				if flush == nil {
					flush = time.After(heldDeletionDelay)
				}
			}
		case <-flush:
			flush = nil
			ids := pending
			pending = map[string]bool{}
			s.applyHeldDeletionsWhere(ctx, func(f *SyncFolder) bool { return ids[f.STFolderID] })
		}
	}
}

// setIncomingBudgets tells Syncthing how much more each of the owner's
// receiving folders may pull in, so it can refuse, file by file, what does
// not fit (patches/syncthing/0002-*). Every one of the owner's receiving
// folders draws on the same quota, so each gets the whole remainder.
//
// shortcut: two folders of the same owner can therefore each pull the
// remainder and together pass the quota. Bounded and self-correcting — the
// hold above catches it within a minute, and the web/API path stays exact.
// Dividing the remainder between folders would be worse: a user with five
// folders could not receive a file bigger than a fifth of what is free.
// Upgrade this when a user really syncs several folders near their limit.
//
// The caller holds quotaMu.
func (s *Service) setIncomingBudgets(ctx context.Context, folders []*SyncFolder, used, limit uint64) {
	for _, f := range folders {
		budget := int64(0) // no quota, no budget
		if limit > 0 {
			budget = int64(limit - min(used, limit))
			if budget == 0 {
				// 0 is "no budget" to Syncthing, and this is the opposite:
				// nothing fits. One byte says that without a second meaning.
				budget = 1
			}
		}
		if f.Paused || !receives(f.Mode) {
			budget = 0
		}
		if s.quotaBudget[f.STFolderID] == budget {
			continue
		}
		if err := s.st.setFolderIncomingQuota(ctx, f.STFolderID, budget); err != nil {
			log.Printf("sync quota monitor: budget of %s: %v", f.STFolderID, err)
			continue
		}
		s.quotaBudget[f.STFolderID] = budget
	}
}

// refreshIncomingBudget recomputes the budget of the folder with this
// Syncthing ID and of every other folder of the same owner, with a usage
// figure read now. Called when a device announces changes, just before the
// pull starts.
func (s *Service) refreshIncomingBudget(ctx context.Context, stFolderID string) {
	s.quotaMu.Lock()
	defer s.quotaMu.Unlock()
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return
	}
	for _, owner := range owners {
		if owner.QuotaBytes == 0 {
			continue
		}
		folders, err := s.storage.ForUser(owner.ID).ListFolders()
		if err != nil {
			continue
		}
		mine := false
		for _, f := range folders {
			if f.STFolderID == stFolderID {
				mine = true
			}
		}
		if !mine {
			continue
		}
		used, limit, err := quotaUsage(owner, 0)
		if err != nil {
			return
		}
		s.setIncomingBudgets(ctx, folders, used, limit)
		return
	}
}

// quotaFreed asks RunQuotaHold to re-check the quotas now — after the
// Lixeira or old versions were deleted. Never blocks; one pending ask is
// enough.
func (s *Service) quotaFreed() {
	select {
	case s.quotaKick <- struct{}{}:
	default:
	}
}

// QuotaChanged re-checks the quotas now, after an admin changed a user's
// quota (or the server's settings): raising it used to release a held
// folder only on the next one-minute pass.
func (s *Service) QuotaChanged() {
	if s != nil {
		s.quotaFreed()
	}
}

// ApplyHeldDeletions runs applyHeldDeletions for every held folder.
func (s *Service) ApplyHeldDeletions(ctx context.Context) {
	s.applyHeldDeletionsWhere(ctx, func(*SyncFolder) bool { return true })
}

// applyHeldDeletionsWhere runs applyHeldDeletions for the held folders
// match accepts.
func (s *Service) applyHeldDeletionsWhere(ctx context.Context, match func(*SyncFolder) bool) {
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return
	}
	for _, owner := range owners {
		folders, err := s.storage.ForUser(owner.ID).ListFolders()
		if err != nil {
			continue
		}
		for _, folder := range folders {
			if !folder.QuotaHeld || folder.Paused || !match(folder) {
				continue
			}
			if _, err := s.applyHeldDeletions(ctx, owner.ID, folder); err != nil {
				log.Printf("sync quota monitor: applying deletions to %s: %v", folder.STFolderID, err)
			}
		}
	}
}

// heldDeletions picks, from what a held folder's devices changed, the
// deletions to apply here — never a path that leaves the folder or lies
// inside .stversions — files before directories, deepest directories
// first, so each directory is empty by the time its turn comes.
func heldDeletions(needed []stNeedFile) (files, dirs []string) {
	for _, n := range needed {
		if !n.Deleted {
			continue
		}
		rel := filepath.ToSlash(filepath.Clean("/" + n.Name))
		rel = strings.TrimPrefix(rel, "/")
		if rel == "" || rel == "." || insideVersions(rel) {
			continue
		}
		if n.Type == "FILE_INFO_TYPE_DIRECTORY" || n.Type == "DIRECTORY" {
			dirs = append(dirs, rel)
		} else {
			files = append(files, rel)
		}
	}
	sort.Strings(files)
	sort.Slice(dirs, func(i, j int) bool { return len(dirs[i]) > len(dirs[j]) })
	return files, dirs
}

// applyHeldDeletions applies the deletions a held folder's devices made:
// each file is kept in the Lixeira (archived like any delete) and removed
// here; emptied directories go too; then Syncthing rescans so the deletion
// is in this server's index and stops being "needed". Returns how many
// files it removed. Never acts on a folder whose marker is gone.
func (s *Service) applyHeldDeletions(ctx context.Context, ownerUserID uint, folder *SyncFolder) (int, error) {
	root, err := s.resolveScopedPath(ownerUserID, folder.PathRelative)
	if err != nil || !FolderMarkerPresent(root) {
		return 0, err
	}
	needed, err := s.st.neededFiles(ctx, folder.STFolderID)
	if err != nil {
		return 0, err
	}
	files, dirs := heldDeletions(needed)
	if len(files) == 0 && len(dirs) == 0 {
		return 0, nil
	}

	s.pruneMu.Lock()
	keep := s.EffectivePolicy(ownerUserID).KeepPerFile
	removed := 0
	for _, rel := range files {
		info, err := os.Lstat(filepath.Join(root, filepath.FromSlash(rel)))
		if errors.Is(err, fs.ErrNotExist) || (err == nil && info.IsDir()) {
			continue
		}
		if err != nil {
			continue
		}
		// Moving it into .stversions is the deletion — and keeps it.
		if err := archiveOneFile(root, filepath.FromSlash(rel), keep); err != nil {
			log.Printf("sync quota monitor: keeping %s before deleting it: %v", rel, err)
			continue
		}
		removed++
	}
	for _, rel := range dirs {
		// Only once empty: whatever is left in it was not deleted there.
		_ = os.Remove(filepath.Join(root, filepath.FromSlash(rel)))
	}
	s.pruneMu.Unlock()

	if err := s.st.rescanFolder(ctx, folder.STFolderID); err != nil {
		return removed, err
	}
	if removed > 0 {
		quota.Invalidate(ownerUserID)
		s.recordAudit(&AuditEntry{
			OwnerUserID: ownerUserID,
			Action:      AuditQuotaDeletes,
			Target:      folderTarget(folder),
			Detail:      fmt.Sprintf("removed=%d", removed),
		})
	}
	return removed, nil
}
