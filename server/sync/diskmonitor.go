package sync

import (
	"context"
	"log"
	"time"
)

// PausedReasonDiskMissing marks a folder the disk monitor paused because its
// .stfolder marker vanished (an external disk unmounted). Only folders with
// this reason are resumed automatically: a pause the owner chose is never
// undone by the monitor.
const PausedReasonDiskMissing = "disk-missing"

// DiskMonitorInterval is how often RunDiskMonitor checks every folder.
const DiskMonitorInterval = time.Minute

// RunDiskMonitor checks every synced folder of every owner each interval
// until ctx is done. A folder whose marker is gone is paused (and recorded
// in the audit log as an action of the server itself); once the marker is
// back, a folder this monitor paused is resumed, and one Syncthing left in
// error after a gap too short for this monitor to see is rescanned. Syncthing on its own also
// refuses to sync a folder without its marker — this makes that explicit
// and visible (paused + reason + audit), instead of an error state nobody
// is told about.
func (s *Service) RunDiskMonitor(ctx context.Context, interval time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		s.CheckFolderDisks(ctx)
		s.SweepQuotas(ctx)
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}

// CheckFolderDisks runs one monitor pass. Errors are logged per folder and
// retried on the next pass — one unreachable folder never blocks the rest.
func (s *Service) CheckFolderDisks(ctx context.Context) {
	s.createMu.Lock()
	s.settleMoves()
	s.createMu.Unlock()

	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		log.Printf("sync disk monitor: listing users: %v", err)
		return
	}
	for _, owner := range owners {
		folders, err := s.storage.ForUser(owner.ID).ListFolders()
		if err != nil {
			log.Printf("sync disk monitor: listing folders of user %d: %v", owner.ID, err)
			continue
		}
		for _, folder := range folders {
			if !s.followDisk(ctx, folder) {
				continue
			}
			// The marker vanished and came back between two passes (a
			// quick remount): this monitor never paused the folder, but
			// Syncthing saw the gap and stopped it with an error it only
			// re-checks on its own rescan interval — an hour of nothing
			// syncing with the disk already back. A scan clears it now.
			state, err := s.st.folderStatus(ctx, folder.STFolderID)
			if err != nil || state != "error" {
				continue
			}
			if err := s.st.rescanFolder(ctx, folder.STFolderID); err != nil {
				log.Printf("sync disk monitor: rescanning %s: %v", folder.STFolderID, err)
				continue
			}
			log.Printf("sync disk monitor: asked Syncthing to rescan %q (%s), stuck in error with its marker present", folder.PathRelative, folder.STFolderID)
		}
	}
}

// followDisk pauses or resumes one folder as its marker goes or comes back,
// and reports whether it is running with its marker present.
func (s *Service) followDisk(ctx context.Context, folder *SyncFolder) (running bool) {
	// Asked before taking the lock: Syncthing may be slow to answer, and a
	// stale answer only repeats what the record says.
	cfg, cfgErr := s.st.folderPlace(ctx, folder.STFolderID)

	s.createMu.Lock()
	defer s.createMu.Unlock()
	scoped := s.storage.ForUser(folder.OwnerUserID)
	// As it is now: it may have been moved, paused or removed meanwhile.
	now, err := scoped.GetFolder(folder.ID)
	if err != nil {
		return false
	}
	*folder = *now
	absPath, err := s.resolveScopedPath(folder.OwnerUserID, folder.PathRelative)
	if err != nil {
		return false
	}
	missing := !FolderMarkerPresent(absPath)
	if !missing && cfgErr == nil {
		if err := s.matchSyncthing(ctx, folder, absPath, cfg); err != nil {
			log.Printf("sync disk monitor: correcting where %s runs: %v", folder.STFolderID, err)
			return false
		}
	}

	switch {
	case missing && !folder.Paused:
		if err := s.st.pauseFolder(ctx, folder.STFolderID, true); err != nil {
			log.Printf("sync disk monitor: pausing %s: %v", folder.STFolderID, err)
			return false
		}
		err := scoped.UpdateFolder(folder, func(f *SyncFolder) {
			f.Paused, f.PausedReason = true, PausedReasonDiskMissing
		})
		if err != nil {
			log.Printf("sync disk monitor: saving %s: %v", folder.STFolderID, err)
			return false
		}
		s.recordAudit(&AuditEntry{OwnerUserID: folder.OwnerUserID, Action: AuditDiskMissing, Target: folderTarget(folder)})
		log.Printf("sync disk monitor: paused %q (%s): .stfolder marker missing", folder.PathRelative, folder.STFolderID)
		return false

	case !missing && folder.Paused && folder.PausedReason == PausedReasonDiskMissing:
		if err := s.st.pauseFolder(ctx, folder.STFolderID, false); err != nil {
			log.Printf("sync disk monitor: resuming %s: %v", folder.STFolderID, err)
			return false
		}
		err := scoped.UpdateFolder(folder, func(f *SyncFolder) {
			f.Paused, f.PausedReason = false, ""
		})
		if err != nil {
			log.Printf("sync disk monitor: saving %s: %v", folder.STFolderID, err)
			return false
		}
		s.recordAudit(&AuditEntry{OwnerUserID: folder.OwnerUserID, Action: AuditDiskBack, Target: folderTarget(folder)})
		log.Printf("sync disk monitor: resumed %q (%s): marker is back", folder.PathRelative, folder.STFolderID)
		return false
	}
	return !missing && !folder.Paused
}

// DiskAlert is one folder the disk monitor currently holds paused.
type DiskAlert struct {
	FolderID    string `json:"folderId"`
	OwnerUserID uint   `json:"ownerUserId"`
	Target      string `json:"target"`
}

// DiskAlerts lists every folder (any owner) currently paused by the disk
// monitor — for the admin-wide warning; owners already see their own
// folders' diskMissing state.
func (s *Service) DiskAlerts() ([]DiskAlert, error) {
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return nil, err
	}
	alerts := []DiskAlert{}
	for _, owner := range owners {
		folders, err := s.storage.ForUser(owner.ID).ListFolders()
		if err != nil {
			return nil, err
		}
		for _, f := range folders {
			if f.Paused && f.PausedReason == PausedReasonDiskMissing {
				alerts = append(alerts, DiskAlert{FolderID: f.ID, OwnerUserID: owner.ID, Target: folderTarget(f)})
			}
		}
	}
	return alerts, nil
}
