package sync

import (
	"log"
	"strings"
	"time"
)

// AuditAction names one kind of sync action recorded in the audit log. The
// values are stable identifiers (the web UI translates them), never prose.
type AuditAction string

const (
	AuditFolderCreate   AuditAction = "folder.create"
	AuditFolderDelete   AuditAction = "folder.delete"
	AuditFolderMove     AuditAction = "folder.move"
	AuditFolderPause    AuditAction = "folder.pause"
	AuditFolderResume   AuditAction = "folder.resume"
	AuditFolderSettings AuditAction = "folder.settings"
	AuditFolderIgnores  AuditAction = "folder.ignores"
	AuditConflictKeep   AuditAction = "conflict.keep-copy"
	AuditConflictDrop   AuditAction = "conflict.keep-current"
	AuditVersionRestore AuditAction = "version.restore"
	AuditDevicePair     AuditAction = "device.pair"
	AuditDeviceRevoke   AuditAction = "device.revoke"
	AuditDiskMissing    AuditAction = "folder.disk-missing"
	AuditDiskBack       AuditAction = "folder.disk-back"
	AuditVersionPrune   AuditAction = "version.prune"
	AuditVersionPurge   AuditAction = "version.purge"
	AuditTrashEmpty     AuditAction = "trash.empty"
	AuditQuotaFull      AuditAction = "folder.quota-full"
	AuditQuotaBack      AuditAction = "folder.quota-back"
	// AuditFolderGuests: the folder is now shared with these users' devices
	// (Compartilhar com pessoas, server/sharing).
	AuditFolderGuests AuditAction = "folder.guests"
	AuditQuotaDeletes AuditAction = "folder.quota-deletes"
)

// auditKeep bounds the log: once it holds more than this many entries, the
// oldest are pruned (see StorageBackend.PruneAudit). Enough for months of a
// small instance's history without the database growing forever.
const auditKeep = 5000

// AuditEntry is one recorded sync action. ActorUserID is who did it (0 for
// the server itself, e.g. the disk monitor); OwnerUserID whose data it
// touched. Target is a human label (folder label/path, device name) — never
// a Syncthing Device ID, the same invariant redactDevice enforces for API
// responses.
type AuditEntry struct {
	ID          int         `storm:"id,increment" json:"id"`
	Time        time.Time   `json:"time"`
	ActorUserID uint        `json:"actorUserId"`
	OwnerUserID uint        `storm:"index" json:"ownerUserId"`
	Action      AuditAction `json:"action"`
	Target      string      `json:"target"`
	Detail      string      `json:"detail,omitempty"`
}

// audit records an action taken by ownerUserID on their own sync data.
// Best-effort by design: a failed audit write is logged, never turned into a
// failure of the action that already happened.
func (s *Service) audit(ownerUserID uint, action AuditAction, target, detail string) {
	s.recordAudit(&AuditEntry{
		ActorUserID: ownerUserID,
		OwnerUserID: ownerUserID,
		Action:      action,
		Target:      target,
		Detail:      detail,
	})
}

func (s *Service) recordAudit(e *AuditEntry) {
	e.Time = time.Now()
	if err := s.storage.back.SaveAudit(e); err != nil {
		log.Printf("sync audit: recording %s on %q: %v", e.Action, e.Target, err)
		return
	}
	if e.ID%100 == 0 {
		if err := s.storage.back.PruneAudit(auditKeep); err != nil {
			log.Printf("sync audit: pruning: %v", err)
		}
	}
}

// ListAudit returns the most recent audit entries, newest first: only
// ownerUserID's own when all is false, every user's when all is true (the
// caller decides who may ask for all — the HTTP layer restricts it to
// admins).
func (s *Service) ListAudit(ownerUserID uint, all bool, limit int) ([]*AuditEntry, error) {
	if limit <= 0 {
		limit = 200
	}
	if limit > auditKeep {
		// Everything kept (Atividade says "as últimas 5000").
		limit = auditKeep
	}
	if all {
		return s.storage.back.RecentAudit(nil, limit)
	}
	return s.storage.back.RecentAudit(&ownerUserID, limit)
}

// folderTarget is the human label an audit entry shows for a folder.
func folderTarget(f *SyncFolder) string {
	if f.PathRelative == "" {
		// The user's root ("Meus arquivos"): no path to add — it used to
		// read "Meus arquivos ()".
		return f.Label
	}
	if f.Label != "" && f.Label != strings.Trim(f.PathRelative, "/") && f.Label != f.PathRelative {
		return f.Label + " (" + f.PathRelative + ")"
	}
	return f.PathRelative
}
