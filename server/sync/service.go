package sync

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	gosync "sync"
	"time"

	"golang.org/x/sync/errgroup"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// stFolderMarker is the file Syncthing requires at a folder's root before it
// will sync it — and, critically, the safety net against an unmounted
// external disk being read as "the folder is now empty, propagate the
// deletion" (see docs/decisoes/fork-e-sync.md and docs/arquitetura.md).
// Syncthing refuses to touch a folder whose marker is missing; Service
// mirrors that refusal on the way in. For an already-registered folder that
// loses its marker, the disk monitor (diskmonitor.go) pauses it explicitly
// with PausedReason "disk-missing", records it in the audit log and lists it
// for admins, then resumes it once the marker is back.
const stFolderMarker = ".stfolder"

var ErrPathEscapesScope = errors.New("sync: path escapes the user's scope")

// ErrFolderOverlap: the folder is, contains, or sits inside one already
// synced on this server, by whichever account.
var ErrFolderOverlap = errors.New("sync: folder overlaps a synced folder")

// PairingTokenTTL bounds how long a pairing code (from IssuePairingToken) is
// valid before a device must request a new one.
const PairingTokenTTL = 10 * time.Minute

// Service orchestrates the sync domain: SyncFolder/DeviceLink storage plus
// the Syncthing sidecar's config API, translating between the two.
type Service struct {
	storage                *Storage
	users                  users.Store
	serverRoot             string
	followExternalSymlinks bool
	st                     *stAPI
	events                 *EventBroker

	// retentionDefault returns the instance-wide retention policy (the
	// admin's setting); nil until SetRetentionDefault, meaning
	// retention.Default(). A function, not a value, so a change an admin
	// saves applies without restarting.
	retentionDefault func() *retention.Policy

	// createMu keeps two folder creations from both passing checkOverlap,
	// and a move (movefolder.go) apart from whatever else creates, removes,
	// pauses or resumes a folder.
	createMu gosync.Mutex

	// pathsMu is held for writing while folders and their shares change
	// address (never during a call to Syncthing). Taken after createMu.
	pathsMu gosync.RWMutex

	// moveShares: see SetShareMover.
	moveShares func(ownerUserID uint, from, to string) error

	// pruneMu serializes pruner runs (versionprune.go): the periodic pass,
	// the one after an archive and the one after a policy change never
	// walk and delete in the same .stversions at once.
	pruneMu gosync.Mutex

	// quotaMu serializes CheckQuotas (the disk monitor's loop and
	// quotaFreed both run it); quotaKick asks RunQuotaHold to run it now.
	quotaMu   gosync.Mutex
	quotaKick chan struct{}

	// quotaBudget is the last maxIncomingBytes written to Syncthing for
	// each folder, so a budget that did not move is not written again:
	// every write commits Syncthing's config to disk, and the sweep runs
	// every minute. Empty after a restart, which costs one write per
	// folder on the first sweep. Guarded by quotaMu.
	quotaBudget map[string]int64

	// pairMu keeps pairing and the orphan-device sweep apart: PairDevice
	// registers the device with Syncthing before saving its link, and a
	// sweep landing in that gap would read the device as an orphan and
	// remove it from under the pairing (orphans.go).
	pairMu gosync.RWMutex
}

// SetRetentionDefault wires the instance-wide retention policy (see
// EffectivePolicy).
func (s *Service) SetRetentionDefault(fn func() *retention.Policy) {
	s.retentionDefault = fn
}

// EffectivePolicy is the retention policy that applies to ownerUserID: their
// own override when an admin set one, else the instance default. Read
// through the users package's public API, never its storage.
func (s *Service) EffectivePolicy(ownerUserID uint) retention.Policy {
	var instance *retention.Policy
	if s.retentionDefault != nil {
		instance = s.retentionDefault()
	}
	var own *retention.Policy
	if owner, err := s.users.Get(s.serverRoot, s.followExternalSymlinks, ownerUserID); err == nil {
		own = owner.VersionRetention
	}
	return retention.Effective(own, instance)
}

// NewService builds a Service. engine is the syncthingmgr.Engine managing
// the sidecar (declared here as the minimal engineClient interface so this
// package does not import syncthingmgr just for a type name).
func NewService(storage *Storage, usersStore users.Store, serverRoot string, followExternalSymlinks bool, engine engineClient) *Service {
	return &Service{
		storage:                storage,
		users:                  usersStore,
		serverRoot:             serverRoot,
		followExternalSymlinks: followExternalSymlinks,
		st:                     &stAPI{engine: engine},
		events:                 newEventBroker(engine),
		quotaKick:              make(chan struct{}, 1),
		quotaBudget:            map[string]int64{},
	}
}

// Events returns the shared Syncthing event broker, for a WebSocket handler
// to subscribe to.
func (s *Service) Events() *EventBroker { return s.events }

// EngineLogs returns the Syncthing sidecar's most recent stdout/stderr
// lines, for an admin troubleshooting endpoint.
func (s *Service) EngineLogs() []string { return s.st.engine.RecentLogs() }

// EnsureFolderSyncSettings applies each SyncFolder's own
// VersionsToKeep/MaxConflicts/IgnoreDelete to every existing folder across
// every owner — folders created before these fields existed in addFolder
// never got them set, and there is no other reconciliation path that would
// catch them up. VersionsToKeep and MaxConflicts get backfilled to the
// product default here (and persisted, so the UI has a real number to show)
// when still at their pre-migration zero value, rather than silently
// reapplying a fixed config that would clobber a value the owner already
// customized; IgnoreDelete's zero value (false) is already Syncthing's own
// default, so it never needs backfilling. Idempotent (PATCHing the same
// config repeatedly is a no-op on Syncthing's side), so it's safe to call on
// every backend startup as an ongoing catch-up pass rather than a one-time
// migration script.
func (s *Service) EnsureFolderSyncSettings(ctx context.Context) error {
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return fmt.Errorf("listing users: %w", err)
	}
	// Reading the folders out is cheap and local; what takes time is the
	// round trip to Syncthing for each one. Same reasoning as the pairing
	// loop below: each folder is a distinct config sub-resource
	// (/rest/config/folders/{id}), so one folder's read-modify-write never
	// touches another's. Sequential, this pass ran a whole server's folders
	// one at a time against a single 30s budget at every boot.
	type pending struct {
		scoped *UserScoped
		folder *SyncFolder
		policy retention.Policy
	}
	var work []pending
	for _, owner := range owners {
		scoped := s.storage.ForUser(owner.ID)
		folders, err := scoped.ListFolders()
		if err != nil {
			return fmt.Errorf("listing folders for user %d: %w", owner.ID, err)
		}
		policy := s.EffectivePolicy(owner.ID)
		for _, folder := range folders {
			work = append(work, pending{scoped: scoped, folder: folder, policy: policy})
		}
	}

	group, groupCtx := errgroup.WithContext(ctx)
	// Bounded: this runs at every boot over every folder of every user, and
	// an unbounded fan-out would open the whole server's folders against
	// Syncthing's API at once.
	group.SetLimit(8)
	for _, w := range work {
		group.Go(func() error {
			folder := w.folder
			if folder.VersionsToKeep != w.policy.KeepPerFile || folder.MaxConflicts <= 0 {
				err := w.scoped.UpdateFolder(folder, func(f *SyncFolder) {
					f.VersionsToKeep = w.policy.KeepPerFile
					if f.MaxConflicts <= 0 {
						f.MaxConflicts = defaultMaxConflicts
					}
				})
				if err != nil {
					return fmt.Errorf("backfilling sync settings for folder %s: %w", folder.STFolderID, err)
				}
			}
			if err := s.st.setFolderSyncSettings(groupCtx, folder.STFolderID, w.policy, folder.MaxConflicts, folder.IgnoreDelete); err != nil {
				return fmt.Errorf("setting sync settings for folder %s: %w", folder.STFolderID, err)
			}
			return nil
		})
	}
	return group.Wait()
}

// resolveScopedPath resolves pathRelative (as the API receives it, relative
// to the owner's Scope) to an absolute host path, refusing anything that
// would escape the owner's Scope after cleaning (e.g. "../../etc").
//
// owner.Scope itself is not an absolute path — resolving it against the
// server root is exactly what users.User.Fs/FullPath already does (Clean
// sets up Fs as filepath.Join(baseScope, Scope)), so this reuses that
// instead of re-deriving the join and getting it wrong a second way.
func (s *Service) resolveScopedPath(ownerUserID uint, pathRelative string) (string, error) {
	owner, err := s.users.Get(s.serverRoot, s.followExternalSymlinks, ownerUserID)
	if err != nil {
		return "", err
	}

	base := filepath.Clean(owner.FullPath("/"))
	abs := filepath.Clean(owner.FullPath(pathRelative))

	if !pathWithin(abs, base) {
		return "", ErrPathEscapesScope
	}
	// A symlink inside the scope (they sync too) must not reach out of it:
	// the same refusal files.ScopedFs makes for every other file route.
	if !s.followExternalSymlinks && !pathWithin(realPath(abs), realPath(base)) {
		return "", ErrPathEscapesScope
	}
	return abs, nil
}

// CreateFolder registers a new SyncFolder: resolves and validates the path,
// ensures the .stfolder marker exists, registers it with the Syncthing
// sidecar shared with every device already paired to the owner, and
// persists the record.
//
// versionsToKeep is kept for API compatibility but no longer decides
// anything: how many versions a folder keeps comes from the owner's
// retention policy (EffectivePolicy), set by an admin.
func (s *Service) CreateFolder(ctx context.Context, ownerUserID uint, label, pathRelative string, mode Mode, versionsToKeep, maxConflicts int, ignoreDelete bool) (*SyncFolder, error) {
	policy := s.EffectivePolicy(ownerUserID)
	versionsToKeep = policy.KeepPerFile
	if maxConflicts <= 0 {
		maxConflicts = defaultMaxConflicts
	}

	absPath, err := s.resolveScopedPath(ownerUserID, pathRelative)
	if err != nil {
		return nil, err
	}

	s.createMu.Lock()
	defer s.createMu.Unlock()
	if err := s.checkOverlap(absPath, nil); err != nil {
		return nil, err
	}
	if err := s.RefuseFormerPath(ownerUserID, pathRelative); err != nil {
		return nil, err
	}

	if err := os.MkdirAll(absPath, 0o755); err != nil {
		return nil, fmt.Errorf("creating folder: %w", err)
	}
	if err := ensureFolderMarker(absPath); err != nil {
		return nil, err
	}

	scoped := s.storage.ForUser(ownerUserID)
	devices, err := scoped.ListDevices()
	if err != nil {
		return nil, err
	}
	deviceIDs := make([]string, 0, len(devices))
	for _, d := range devices {
		deviceIDs = append(deviceIDs, d.STDeviceID)
	}

	id, err := randomID()
	if err != nil {
		return nil, err
	}
	stFolderID, err := randomID()
	if err != nil {
		return nil, err
	}

	if err := s.st.addFolder(ctx, stFolderID, label, absPath, mode, deviceIDs, policy, maxConflicts, ignoreDelete); err != nil {
		return nil, err
	}

	folder := &SyncFolder{
		ID:             id,
		OwnerUserID:    ownerUserID,
		STFolderID:     stFolderID,
		Label:          label,
		PathRelative:   pathRelative,
		Mode:           mode,
		VersionsToKeep: versionsToKeep,
		MaxConflicts:   maxConflicts,
		IgnoreDelete:   ignoreDelete,
		CreatedAt:      time.Now(),
	}
	if err := scoped.SaveFolder(folder); err != nil {
		_ = s.st.removeFolder(ctx, stFolderID) // best-effort rollback
		return nil, err
	}
	s.audit(ownerUserID, AuditFolderCreate, folderTarget(folder), string(mode))
	return folder, nil
}

// checkOverlap compares real paths on disk, not paths in a scope: two
// accounts can reach the same directory by different ones, and two synced
// folders over the same files fight over temp files, versions and conflicts.
// The folders in moving (by ID) do not count.
func (s *Service) checkOverlap(absPath string, moving map[string]bool) error {
	folders, err := s.AllFolders()
	if err != nil {
		return err
	}
	want := realPath(absPath)
	for _, f := range folders {
		if moving[f.ID] {
			continue
		}
		abs, err := s.resolveScopedPath(f.OwnerUserID, f.PathRelative)
		if err != nil {
			continue // a broken record must not block everyone else
		}
		have := realPath(abs)
		if pathWithin(want, have) || pathWithin(have, want) {
			return ErrFolderOverlap
		}
	}
	return nil
}

// ErrHoldsSyncedFolder: moving the item would take a synced folder away from
// where its devices expect it.
var ErrHoldsSyncedFolder = errors.New("sync: holds a synced folder")

// RefuseIfSynced returns ErrHoldsSyncedFolder when pathRelative (in
// ownerUserID's files) is a synced folder, of any account, or has one inside:
// for a move to someone else's files, which MoveSynced cannot follow.
func (s *Service) RefuseIfSynced(ownerUserID uint, pathRelative string) error {
	if s == nil {
		return nil
	}
	folders, err := s.syncedUnder(ownerUserID, pathRelative)
	if err == nil && len(folders) > 0 {
		err = ErrHoldsSyncedFolder
	}
	return err
}

// syncedUnder lists the synced folders, of any account, that renaming
// pathRelative (in ownerUserID's files) would take away.
func (s *Service) syncedUnder(ownerUserID uint, pathRelative string) ([]*SyncFolder, error) {
	folders, err := s.AllFolders()
	if err != nil || len(folders) == 0 {
		return nil, err
	}
	abs, err := s.resolveScopedPath(ownerUserID, pathRelative)
	if err != nil {
		return nil, err
	}
	// Renaming a link moves the link, not what it points to.
	moved := filepath.Join(realPath(filepath.Dir(abs)), filepath.Base(abs))
	var under []*SyncFolder
	for _, f := range folders {
		paths := []string{f.PathRelative}
		if f.MovingTo != "" {
			paths = append(paths, f.movedPath())
		}
		for _, p := range paths {
			at, err := s.resolveScopedPath(f.OwnerUserID, p)
			// By name too: a synced folder reached through a link inside
			// pathRelative is somewhere else on disk.
			if (err == nil && pathWithin(realPath(at), moved)) ||
				(f.OwnerUserID == ownerUserID && pathWithin(CleanFolderPath(p), CleanFolderPath(pathRelative))) {
				under = append(under, f)
				break
			}
		}
	}
	return under, nil
}

func pathWithin(p, root string) bool {
	rel, err := filepath.Rel(root, p)
	return err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator))
}

// realPath resolves symlinks in the part of p that exists.
func realPath(p string) string {
	if resolved, err := filepath.EvalSymlinks(p); err == nil {
		return resolved
	}
	dir := filepath.Dir(p)
	if dir == p {
		return p
	}
	return filepath.Join(realPath(dir), filepath.Base(p))
}

// ensureFolderMarker creates the .stfolder marker if absent, without
// touching it (and so without disturbing its mtime) if already present.
func ensureFolderMarker(absPath string) error {
	marker := filepath.Join(absPath, stFolderMarker)
	if _, err := os.Stat(marker); err == nil {
		return nil
	} else if !os.IsNotExist(err) {
		return fmt.Errorf("checking folder marker: %w", err)
	}
	f, err := os.OpenFile(marker, os.O_CREATE|os.O_WRONLY, 0o644)
	if err != nil {
		return fmt.Errorf("creating folder marker: %w", err)
	}
	return f.Close()
}

// FolderMarkerPresent reports whether a registered folder's .stfolder marker
// still exists — the check FolderStatusInfo and the disk monitor use to detect and
// pause a folder whose external disk got unmounted, before Syncthing reads
// the now-empty directory as "everything was deleted."
func FolderMarkerPresent(absPath string) bool {
	_, err := os.Stat(filepath.Join(absPath, stFolderMarker))
	return err == nil
}

func (s *Service) ListFolders(ownerUserID uint) ([]*SyncFolder, error) {
	return s.storage.ForUser(ownerUserID).ListFolders()
}

// ResolveSyncedPath reports which (if any) of ownerUserID's SyncFolders
// contains pathRelative — the same Scope-relative namespace SyncFolder.PathRelative
// already uses (see models.go) and the HTTP resource handlers already pass
// around as r.URL.Path — plus pathRelative's own path relative to that
// folder's root. Returns (nil, "", nil) when pathRelative falls outside every
// registered folder, the common case for most writes. When folders are
// nested, the innermost (longest matching prefix) folder wins.
//
// The folder may be another account's (SyncFolder.OwnerUserID): an admin's
// scope contains everyone's files, and what they replace there reaches that
// person's devices all the same.
func (s *Service) ResolveSyncedPath(ownerUserID uint, pathRelative string) (*SyncFolder, string, error) {
	folders, err := s.ListFolders(ownerUserID)
	if err != nil {
		return nil, "", err
	}

	clean := path.Clean("/" + filepath.ToSlash(pathRelative))

	var best *SyncFolder
	var bestPrefix string
	for _, folder := range folders {
		folderClean := path.Clean("/" + filepath.ToSlash(folder.PathRelative))
		if clean != folderClean && !strings.HasPrefix(clean, folderClean+"/") {
			continue
		}
		if best == nil || len(folderClean) > len(bestPrefix) {
			best = folder
			bestPrefix = folderClean
		}
	}
	if best == nil {
		return s.resolveOthersSyncedPath(ownerUserID, pathRelative)
	}

	rel := strings.TrimPrefix(strings.TrimPrefix(clean, bestPrefix), "/")
	return best, rel, nil
}

// resolveOthersSyncedPath is ResolveSyncedPath against the folders of the
// other accounts, compared by real path on disk like checkOverlap.
func (s *Service) resolveOthersSyncedPath(userID uint, pathRelative string) (*SyncFolder, string, error) {
	folders, err := s.AllFolders()
	if err != nil {
		return nil, "", err
	}
	var abs string
	for _, f := range folders {
		if f.OwnerUserID == userID {
			continue
		}
		if abs == "" {
			if abs, err = s.resolveScopedPath(userID, pathRelative); err != nil {
				return nil, "", err
			}
			// The parent's real path: the item itself may be a symlink.
			abs = filepath.Join(realPath(filepath.Dir(abs)), filepath.Base(abs))
		}
		root, err := s.resolveScopedPath(f.OwnerUserID, f.PathRelative)
		if err != nil {
			continue // a broken record must not block everyone else
		}
		if root = realPath(root); pathWithin(abs, root) {
			rel, err := filepath.Rel(root, abs)
			if err != nil {
				return nil, "", err
			}
			if rel == "." {
				rel = ""
			}
			return f, filepath.ToSlash(rel), nil
		}
	}
	return nil, "", nil
}

func (s *Service) GetFolder(ownerUserID uint, id string) (*SyncFolder, error) {
	return s.storage.ForUser(ownerUserID).GetFolder(id)
}

// FolderStatus returns Syncthing's real current state for a folder (see
// stAPI.folderStatus) — a client fetches this once when it starts watching
// a folder (opening the screen, reconnecting to /api/sync/events) so an
// already-idle folder shows as such immediately, instead of showing an
// "unknown"/placeholder status until the folder's next real state
// transition happens to fire a StateChanged event.
func (s *Service) FolderStatus(ctx context.Context, ownerUserID uint, id string) (string, error) {
	folder, err := s.GetFolder(ownerUserID, id)
	if err != nil {
		return "", err
	}
	// For a client's display: the last known state beats an error while
	// Syncthing is busy (folderSummaryOrLast).
	summary, err := s.st.folderSummaryOrLast(ctx, folder.STFolderID)
	if err != nil {
		return "", err
	}
	return summary.State, nil
}

// FolderStatusInfo is a folder's current sync status for display: what
// Syncthing is doing, how much is still pending, when it last checked and
// changed something, and whether its disk is gone. Timestamps are nil when
// unknown (never happened, or Syncthing could not report them).
type FolderStatusInfo struct {
	// State is Syncthing's raw folder state ("idle", "syncing"…); empty for
	// a paused folder, which Syncthing does not report on.
	State          string     `json:"state"`
	StateChangedAt *time.Time `json:"stateChangedAt,omitempty"`
	// NeedItems is how many files/directories this server still has to
	// fetch or apply to be in sync.
	NeedItems int `json:"needItems"`
	// FileErrors is how many files failed to sync (see FolderErrors).
	// Syncthing keeps such a folder "idle" — without this, a folder with a
	// file it cannot write read as "Em dia".
	FileErrors int        `json:"fileErrors"`
	LastScanAt *time.Time `json:"lastScanAt,omitempty"`
	LastFileAt *time.Time `json:"lastFileAt,omitempty"`
	// DiskMissing is true when the folder's .stfolder marker is gone — the
	// signal that its external disk is unmounted (see FolderMarkerPresent);
	// Syncthing stops such a folder until the marker is back.
	DiskMissing bool `json:"diskMissing"`
	// Stale is true when Syncthing was too busy to answer: State is then
	// empty (unknown — never a remembered "idle") and NeedItems/FileErrors
	// are its last answer (up to 15 min old).
	Stale bool `json:"stale,omitempty"`
	// QuotaFull is true while the quota monitor holds the folder because
	// its owner's quota is full: devices' additions wait, their deletions
	// still apply (quotamonitor.go).
	QuotaFull bool `json:"quotaFull"`
}

func nonZeroTime(t time.Time) *time.Time {
	if t.IsZero() {
		return nil
	}
	return &t
}

// FolderStatusInfo gathers FolderStatusInfo for one of ownerUserID's
// folders. Only the core state is required: statistics are best-effort and
// simply left nil if Syncthing cannot provide them.
func (s *Service) FolderStatusInfo(ctx context.Context, ownerUserID uint, id string) (*FolderStatusInfo, error) {
	folder, err := s.GetFolder(ownerUserID, id)
	if err != nil {
		return nil, err
	}
	info := &FolderStatusInfo{QuotaFull: folder.QuotaHeld}
	if absPath, err := s.resolveScopedPath(ownerUserID, folder.PathRelative); err == nil {
		info.DiskMissing = !FolderMarkerPresent(absPath)
	}

	if !folder.Paused {
		summary, err := s.st.folderSummaryOrLast(ctx, folder.STFolderID)
		if err != nil {
			return nil, err
		}
		info.Stale = summary.Stale
		info.State = summary.State
		info.StateChangedAt = nonZeroTime(summary.StateChanged)
		info.NeedItems = summary.NeedTotalItems
		info.FileErrors = summary.Errors
	}
	if stats, err := s.st.folderStats(ctx); err == nil {
		if st, ok := stats[folder.STFolderID]; ok {
			info.LastScanAt = nonZeroTime(st.LastScan)
			info.LastFileAt = nonZeroTime(st.LastFile.At)
		}
	}
	return info, nil
}

// FileError is one file Syncthing currently reports as failed to sync
// within a folder — distinct from the folder's overall State (see
// FolderStatus): a folder can show state "error" while this list explains
// WHICH files and WHY, the way ownCloud's own activity feed does.
type FileError struct {
	Path string `json:"path"`
	Err  string `json:"error"`
}

// FolderErrors returns the specific per-file sync failures Syncthing has
// recorded for folderID right now (see stAPI.folderErrors).
func (s *Service) FolderErrors(ctx context.Context, ownerUserID uint, id string) ([]FileError, error) {
	folder, err := s.GetFolder(ownerUserID, id)
	if err != nil {
		return nil, err
	}
	raw, err := s.st.folderErrors(ctx, folder.STFolderID)
	if err != nil {
		return nil, err
	}
	// Cleaned for the user: no server path, no disk fill level.
	abs, _ := s.resolveScopedPath(ownerUserID, folder.PathRelative)
	errs := make([]FileError, len(raw))
	for i, e := range raw {
		errs[i] = FileError{Path: e.Path, Err: PublicSyncError(e.Err, abs)}
	}
	return errs, nil
}

// DeleteFolder unregisters a folder from Syncthing and forgets it. When
// deleteFiles is false (the default) the actual files are left untouched —
// only the sync relationship ends; when true they go to the Lixeira.
func (s *Service) DeleteFolder(ctx context.Context, ownerUserID uint, id string, deleteFiles bool) error {
	folder, err := s.forgetFolder(ctx, ownerUserID, id)
	if err != nil {
		return err
	}

	if deleteFiles {
		absPath, err := s.resolveScopedPath(ownerUserID, folder.PathRelative)
		if err != nil {
			return err
		}
		// No longer a synced folder by now, so this keeps it as one of the
		// owner's own files.
		if err := s.TrashBeforeDelete(ownerUserID, folder.PathRelative, true); err != nil {
			return err
		}
		if err := os.RemoveAll(absPath); err != nil {
			return fmt.Errorf("deleting folder contents: %w", err)
		}
	}
	detail := ""
	if deleteFiles {
		detail = "files-deleted"
	}
	s.audit(ownerUserID, AuditFolderDelete, folderTarget(folder), detail)
	return nil
}

// forgetFolder is the part of DeleteFolder that must not meet a move.
func (s *Service) forgetFolder(ctx context.Context, ownerUserID uint, id string) (*SyncFolder, error) {
	s.createMu.Lock()
	defer s.createMu.Unlock()
	s.settleMoves()
	scoped := s.storage.ForUser(ownerUserID)
	folder, err := scoped.GetFolder(id)
	if err != nil {
		return nil, err
	}
	if err := s.st.removeFolder(ctx, folder.STFolderID); err != nil {
		return nil, err
	}
	return folder, scoped.DeleteFolder(id)
}

func (s *Service) SetFolderPaused(ctx context.Context, ownerUserID uint, id string, paused bool) (*SyncFolder, error) {
	s.createMu.Lock()
	defer s.createMu.Unlock()
	scoped := s.storage.ForUser(ownerUserID)
	folder, err := scoped.GetFolder(id)
	if err != nil {
		return nil, err
	}
	if err := s.st.pauseFolder(ctx, folder.STFolderID, paused); err != nil {
		return nil, err
	}
	// An explicit pause/resume by the owner takes over from the disk
	// monitor: a manual pause is never auto-resumed, and a manual resume
	// while the disk is still missing is simply re-paused on the next pass.
	err = scoped.UpdateFolder(folder, func(f *SyncFolder) {
		f.Paused = paused
		f.PausedReason = ""
	})
	if err != nil {
		return nil, err
	}
	action := AuditFolderResume
	if paused {
		action = AuditFolderPause
	}
	s.audit(ownerUserID, action, folderTarget(folder), "")
	return folder, nil
}

// SetFolderSettings changes the folder-level Syncthing config this domain
// lets the owner tune after creation: how many old versions of an
// edited/deleted file the "simple" versioner retains (see
// versioningWithKeep — a non-positive value normalizes to the product
// default, same as CreateFolder), how many ".sync-conflict-*" copies of a
// single file Syncthing keeps before it stops creating more (maxConflicts —
// applied as-is, since 0 is a real, deliberate choice here unlike
// versionsToKeep; see SyncFolder.MaxConflicts), and whether deletions from
// other devices propagate to this folder at all (ignoreDelete).
//
// versionsToKeep is kept for API compatibility and ignored: the owner's
// retention policy decides it (see CreateFolder).
func (s *Service) SetFolderSettings(ctx context.Context, ownerUserID uint, id string, versionsToKeep, maxConflicts int, ignoreDelete bool) (*SyncFolder, error) {
	policy := s.EffectivePolicy(ownerUserID)
	versionsToKeep = policy.KeepPerFile
	scoped := s.storage.ForUser(ownerUserID)
	folder, err := scoped.GetFolder(id)
	if err != nil {
		return nil, err
	}
	if err := s.st.setFolderSyncSettings(ctx, folder.STFolderID, policy, maxConflicts, ignoreDelete); err != nil {
		return nil, err
	}
	err = scoped.UpdateFolder(folder, func(f *SyncFolder) {
		f.VersionsToKeep = versionsToKeep
		f.MaxConflicts = maxConflicts
		f.IgnoreDelete = ignoreDelete
	})
	if err != nil {
		return nil, err
	}
	s.audit(ownerUserID, AuditFolderSettings, folderTarget(folder),
		fmt.Sprintf("versions=%d conflicts=%d ignoreDelete=%t", versionsToKeep, maxConflicts, ignoreDelete))
	return folder, nil
}

// ListIgnorePatterns returns the folder's current .stignore pattern lines,
// straight from Syncthing — the sync domain doesn't duplicate them in its
// own storage, since Syncthing is already the source of truth.
func (s *Service) ListIgnorePatterns(ctx context.Context, ownerUserID uint, id string) ([]string, error) {
	scoped := s.storage.ForUser(ownerUserID)
	folder, err := scoped.GetFolder(id)
	if err != nil {
		return nil, err
	}
	return s.st.getIgnores(ctx, folder.STFolderID)
}

// SetIgnorePatterns replaces the folder's entire .stignore pattern list.
func (s *Service) SetIgnorePatterns(ctx context.Context, ownerUserID uint, id string, patterns []string) error {
	scoped := s.storage.ForUser(ownerUserID)
	folder, err := scoped.GetFolder(id)
	if err != nil {
		return err
	}
	if err := s.st.setIgnores(ctx, folder.STFolderID, patterns); err != nil {
		return err
	}
	s.audit(ownerUserID, AuditFolderIgnores, folderTarget(folder), fmt.Sprintf("%d patterns", len(patterns)))
	return nil
}

// IssuePairingCode starts a device pairing flow for ownerUserID.
func (s *Service) IssuePairingCode(ownerUserID uint) (*PairingToken, error) {
	return s.storage.ForUser(ownerUserID).IssuePairingToken(PairingTokenTTL)
}

// PairDevice completes a pairing flow: code identifies the owner (issued via
// IssuePairingCode), stDeviceID/name/platform describe the device asking to
// join — this is the one place the real Syncthing device ID is accepted from
// a client, and it is never echoed back. Every one of the owner's existing
// folders is shared with the newly paired device.
func (s *Service) PairDevice(ctx context.Context, code, stDeviceID, name, platform string) (*DeviceLink, error) {
	// Held for the whole pairing: between addDevice and SaveDevice below
	// this device belongs to Syncthing and to nobody else, which is exactly
	// what the orphan sweep looks for.
	s.pairMu.RLock()
	defer s.pairMu.RUnlock()

	ownerUserID, err := s.storage.ConsumePairingToken(code)
	if err != nil {
		return nil, err
	}

	if err := s.st.addDevice(ctx, stDeviceID, name); err != nil {
		return nil, err
	}

	id, err := randomID()
	if err != nil {
		return nil, err
	}
	link := &DeviceLink{
		ID:         id,
		STDeviceID: stDeviceID,
		Name:       name,
		Platform:   platform,
		PairedAt:   time.Now(),
	}
	scoped := s.storage.ForUser(ownerUserID)
	// Saved before sharing any pre-existing folder with the device below:
	// if a share call fails partway through, the device is already
	// registered with the Syncthing sidecar (addDevice above), and without
	// this link saved first the owner would have no way to see or revoke it
	// through the API — an orphan visible to Syncthing but invisible to us.
	if err := scoped.SaveDevice(link); err != nil {
		return nil, err
	}

	folders, err := scoped.ListFolders()
	if err != nil {
		return nil, err
	}
	// Each folder is a distinct Syncthing config sub-resource
	// (/rest/config/folders/{id}), so sharing them with the new device is
	// safe to do concurrently — one folder's read-modify-write round trip
	// never touches another's. Sequential was fine for a handful of
	// folders, but made pairing noticeably slower for a user with many.
	group, groupCtx := errgroup.WithContext(ctx)
	for _, f := range folders {
		stFolderID := f.STFolderID
		group.Go(func() error {
			return s.st.shareFolderWithDevice(groupCtx, stFolderID, stDeviceID)
		})
	}
	if err := group.Wait(); err != nil {
		return nil, err
	}

	s.audit(ownerUserID, AuditDevicePair, name, platform)
	return link, nil
}

func (s *Service) ListDevices(ownerUserID uint) ([]*DeviceLink, error) {
	return s.storage.ForUser(ownerUserID).ListDevices()
}

// DeviceStatus is a paired device plus its live presence. The embedded
// DeviceLink still carries STDeviceID — HTTP handlers must redact it.
type DeviceStatus struct {
	*DeviceLink
	// Connected is nil when Syncthing could not report connections.
	Connected  *bool      `json:"connected,omitempty"`
	LastSeenAt *time.Time `json:"lastSeenAt,omitempty"`
}

// ListDeviceStatuses is ListDevices plus each device's live presence,
// translated from Syncthing's per-device-ID connection data. Presence is
// best-effort: if Syncthing cannot answer, devices are still listed.
func (s *Service) ListDeviceStatuses(ctx context.Context, ownerUserID uint) ([]DeviceStatus, error) {
	devices, err := s.ListDevices(ownerUserID)
	if err != nil {
		return nil, err
	}
	connected, connErr := s.st.connectedDevices(ctx)
	lastSeen, _ := s.st.deviceLastSeen(ctx)

	res := make([]DeviceStatus, len(devices))
	for i, d := range devices {
		res[i] = DeviceStatus{DeviceLink: d}
		if connErr == nil {
			c := connected[d.STDeviceID]
			res[i].Connected = &c
		}
		if t, ok := lastSeen[d.STDeviceID]; ok {
			res[i].LastSeenAt = nonZeroTime(t)
		}
	}
	return res, nil
}

// RevokeDevice removes a device from Syncthing entirely (it stops syncing
// with every folder at once) and forgets the link.
func (s *Service) RevokeDevice(ctx context.Context, ownerUserID uint, id string) error {
	scoped := s.storage.ForUser(ownerUserID)
	device, err := scoped.GetDevice(id)
	if err != nil {
		return err
	}
	if err := s.st.removeDevice(ctx, device.STDeviceID); err != nil {
		return err
	}
	if err := scoped.DeleteDevice(id); err != nil {
		return err
	}
	s.audit(ownerUserID, AuditDeviceRevoke, device.Name, device.Platform)
	return nil
}

// ForgetDeletedUsers takes the folders and devices of accounts that no
// longer exist off Syncthing — they would keep syncing, with nobody left to
// see or revoke them. The files stay where they are.
func (s *Service) ForgetDeletedUsers(ctx context.Context) error {
	// Read before the users: an account created in between must not look
	// deleted.
	folders, err := s.storage.back.AllFolders()
	if err != nil {
		return err
	}
	devices, err := s.storage.back.AllDevices()
	if err != nil {
		return err
	}
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return err
	}
	exists := map[uint]bool{}
	for _, o := range owners {
		exists[o.ID] = true
	}
	inUse := map[string]bool{}
	for _, d := range devices {
		inUse[d.STDeviceID] = inUse[d.STDeviceID] || exists[d.OwnerUserID]
	}
	var errs error
	for _, f := range folders {
		if !exists[f.OwnerUserID] {
			errs = errors.Join(errs, s.DeleteFolder(ctx, f.OwnerUserID, f.ID, false))
		}
	}
	for _, d := range devices {
		switch {
		case exists[d.OwnerUserID]:
		case inUse[d.STDeviceID]: // the same computer, now on another account
			errs = errors.Join(errs, s.storage.back.DeleteDevice(d.ID))
		default:
			errs = errors.Join(errs, s.RevokeDevice(ctx, d.OwnerUserID, d.ID))
		}
	}
	return errs
}

// EngineStatus reports the Syncthing sidecar's own lifecycle state (running,
// restart count, last error) — for an admin status panel, not per-folder
// sync progress.
func (s *Service) EngineStatus() syncthingmgr.Status {
	return s.st.engine.Status()
}

// SyncListenPort is the TCP port this server accepts sync connections on.
// A client needs it to dial the server directly: without an address, the
// device it adds is "dynamic" and only local broadcast, the public
// discovery servers or a public relay can bring the two together — none of
// which works through NAT without help, and all of which hand the device
// ID and the traffic to a third party. Unreadable configuration falls back
// to Syncthing's own default rather than failing the call: a wrong port
// costs a discovery round, a failed call costs the pairing.
func (s *Service) SyncListenPort(ctx context.Context) int {
	port, err := s.st.listenPort(ctx)
	if err != nil || port == 0 {
		return defaultSyncPort
	}
	return port
}

// NoticeLocalChange tells Syncthing to look at a path our own HTTP API
// just wrote, deleted or moved inside a synced folder, so the change
// reaches the owner's devices now instead of whenever Syncthing next
// walks the whole folder on its own.
//
// Why this is needed at all, since every folder runs with
// fsWatcherEnabled and a 2 s delay: the watcher depends on the operating
// system's change notifications reaching the process, and on Docker
// Desktop (Windows, and macOS for the same reason) they do not cross a
// bind mount into the Linux VM. Measured here on 2026-11-08: a file
// uploaded through the web API was still invisible to the server's own
// Syncthing a minute later — `fsWatcherEnabled: true`, no error in its
// log — and appeared the instant a scan was asked for. Without this, a
// deployment on Docker Desktop syncs nothing anyone does on the web until
// the hourly rescan. On Linux, where the watcher works, this only makes
// the same change land a second or two sooner.
//
// Best-effort by design: the write already succeeded and the data is on
// disk, so a failure here must never turn into an error for the person
// who uploaded. The worst case is the latency we had before.
//
// pathRelative is in the owner's scope, like ArchiveBeforeWrite's.
func (s *Service) NoticeLocalChange(ctx context.Context, ownerUserID uint, pathRelative string) {
	if s == nil {
		return
	}
	folder, relInFolder, err := s.ResolveSyncedPath(ownerUserID, pathRelative)
	if err != nil || folder == nil || folder.Paused {
		return
	}
	// A write at the folder root itself ("" after resolving) means scan the
	// folder; Syncthing takes an empty "sub" as exactly that.
	_ = s.st.rescanPath(ctx, folder.STFolderID, relInFolder)
}

// EngineOptions is what the deployment decided about the sync engine's
// network — see Service.EnsureEngineOptions.
type EngineOptions struct {
	// ListenPort, when above zero, is the single port (TCP and QUIC) the
	// server accepts sync connections on; zero keeps whatever Syncthing
	// is configured with. Clients learn it by themselves, from
	// SyncListenPort — nothing has to be configured on their side.
	ListenPort int

	// UsePublicServers keeps Syncthing's global discovery and its public
	// relay pool in use. Off (the default) the server talks to no
	// third-party infrastructure at all, and a device can only reach it at
	// the address it was given: see EnsureEngineOptions for what that
	// costs a deployment that never published its sync port.
	UsePublicServers bool
}

// EnsureEngineOptions applies EngineOptions to the Syncthing sidecar, plus
// the two settings this product never wants either way: crash reports and
// usage reports to the Syncthing project's own servers.
//
// With the server's address known to every client (SyncListenPort, and
// SyncApi.serverDevice on the app side), global discovery and the public
// relays stop being how devices meet and become only a way for the device
// ID, the IP addresses and — over a relay — every byte of file data to
// pass through machines nobody here runs.
//
// The cost of switching them off is real and worth stating: a deployment
// whose sync port is NOT reachable from outside (not published, or behind
// a NAT with no forwarding) syncs today *because* of those public
// servers, and loses remote sync entirely without them. That is what
// UsePublicServers is for, and why compose.yaml now insists on publishing
// the port. Local discovery stays on: it is a LAN broadcast involving
// nobody else, and it is what lets a device still find the server on a
// LAN where the address it was given is the wrong one.
//
// Idempotent — PATCHing the same options is a no-op on Syncthing's side —
// so it belongs on every startup rather than in a migration.
func (s *Service) EnsureEngineOptions(ctx context.Context, opts EngineOptions) error {
	st := stEngineOptions{
		GlobalAnnounceEnabled: opts.UsePublicServers,
		RelaysEnabled:         opts.UsePublicServers,
		// Also what switches off STUN, which asks third-party servers for
		// this machine's external address (IsStunDisabled).
		NATEnabled:            opts.UsePublicServers,
		CrashReportingEnabled: false,
		// -1 is Syncthing's "the user declined", as opposed to 0, which
		// means "not asked yet" and leaves the GUI prompting.
		URAccepted: -1,
	}
	if opts.ListenPort > 0 {
		// QUIC on the same number, over UDP: that is the pair Syncthing's
		// own "default" expands to, and the app reads the tcp:// one.
		st.ListenAddresses = []string{
			fmt.Sprintf("tcp://0.0.0.0:%d", opts.ListenPort),
			fmt.Sprintf("quic://0.0.0.0:%d", opts.ListenPort),
		}
	}
	if err := s.st.setOptions(ctx, st); err != nil {
		return fmt.Errorf("applying sync engine options: %w", err)
	}
	return nil
}

// RestartEngine forces an immediate restart of the Syncthing sidecar, e.g.
// for an admin-triggered "restart" action.
func (s *Service) RestartEngine(ctx context.Context) error {
	return s.st.engine.Restart(ctx)
}

// conflictMarker is the substring Syncthing inserts into a filename when it
// keeps both versions of a file that changed on two devices at once (e.g.
// "photo.sync-conflict-20260101-120000-ABCDEFG.jpg").
const conflictMarker = ".sync-conflict-"

// ListConflicts scans a folder for files Syncthing has flagged as
// conflicting, returning their paths relative to the folder root.
func (s *Service) ListConflicts(ownerUserID uint, folderID string) ([]string, error) {
	folder, err := s.GetFolder(ownerUserID, folderID)
	if err != nil {
		return nil, err
	}
	absPath, err := s.resolveScopedPath(ownerUserID, folder.PathRelative)
	if err != nil {
		return nil, err
	}

	conflicts := make([]string, 0)
	err = filepath.WalkDir(absPath, func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			// Archived versions (including discarded conflict copies, see
			// ResolveConflict) live here and are not open conflicts.
			if path != absPath && d.Name() == versionsDirName {
				return fs.SkipDir
			}
			return nil
		}
		if strings.Contains(d.Name(), conflictMarker) {
			rel, relErr := filepath.Rel(absPath, path)
			if relErr != nil {
				return relErr
			}
			conflicts = append(conflicts, filepath.ToSlash(rel))
		}
		return nil
	})
	if err != nil {
		return nil, fmt.Errorf("scanning for conflicts: %w", err)
	}
	return dedupeConflicts(absPath, conflicts), nil
}

// dedupeConflicts drops conflict copies that are byte-for-byte the same as
// another copy of the same file: the server and a device each detect the
// same conflict and each name their own copy (by their own clock), so one
// edit used to show up twice. Only identical bytes collapse; any copy that
// differs is listed. ResolveConflict removes the hidden duplicates along
// with the one acted on.
func dedupeConflicts(absFolder string, conflicts []string) []string {
	sort.Strings(conflicts)
	seen := map[string]bool{}
	out := make([]string, 0, len(conflicts))
	for _, rel := range conflicts {
		original := conflictSuffixRe.ReplaceAllString(rel, "")
		sum, err := fileDigest(filepath.Join(absFolder, filepath.FromSlash(rel)))
		if err != nil {
			out = append(out, rel) // unreadable: list it, never hide it
			continue
		}
		key := original + "\x00" + sum
		if seen[key] {
			continue
		}
		seen[key] = true
		out = append(out, rel)
	}
	return out
}

// fileDigest is a file's SHA-256, hex.
func fileDigest(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// identicalConflictCopies lists the other conflict copies of the same file,
// next to conflictAbs, with exactly its bytes — the duplicates
// dedupeConflicts hid.
func identicalConflictCopies(conflictAbs string) []string {
	want, err := fileDigest(conflictAbs)
	if err != nil {
		return nil
	}
	dir := filepath.Dir(conflictAbs)
	original := conflictSuffixRe.ReplaceAllString(filepath.Base(conflictAbs), "")
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	var out []string
	for _, e := range entries {
		p := filepath.Join(dir, e.Name())
		if e.IsDir() || p == conflictAbs || !conflictSuffixRe.MatchString(e.Name()) ||
			conflictSuffixRe.ReplaceAllString(e.Name(), "") != original {
			continue
		}
		if sum, err := fileDigest(p); err == nil && sum == want {
			out = append(out, p)
		}
	}
	return out
}

// conflictSuffixRe matches the suffix Syncthing appends to a conflicting
// file's name (date, time, and a 7-character short device ID) — used to
// recover the original filename when "keeping" a conflict copy.
var conflictSuffixRe = regexp.MustCompile(`\.sync-conflict-\d{8}-\d{6}-[0-9A-Za-z]{7}`)

// ConflictAction is what to do with a file ListConflicts reported.
type ConflictAction string

const (
	// ConflictActionKeep promotes the conflict copy to be the file's current
	// content (renaming it over the original) and removes the conflict
	// marker from its name. The replaced original is archived first.
	ConflictActionKeep ConflictAction = "manter"
	// ConflictActionDiscard drops the conflict copy, leaving the original
	// file untouched; the copy is archived as a version of the original, so
	// it stays restorable from the folder's versions.
	ConflictActionDiscard ConflictAction = "descartar"
)

// ResolveConflict acts on one file ListConflicts previously reported.
// conflictPathRelative is a path exactly as ListConflicts returned it (folder
// root relative) — conflicts have no opaque ID of their own, so the path
// itself is the identifier.
func (s *Service) ResolveConflict(ownerUserID uint, folderID, conflictPathRelative string, action ConflictAction) error {
	folder, err := s.GetFolder(ownerUserID, folderID)
	if err != nil {
		return err
	}
	absFolderPath, err := s.resolveScopedPath(ownerUserID, folder.PathRelative)
	if err != nil {
		return err
	}

	conflictAbs := filepath.Clean(filepath.Join(absFolderPath, conflictPathRelative))
	if conflictAbs != absFolderPath && !strings.HasPrefix(conflictAbs, absFolderPath+string(filepath.Separator)) {
		return ErrPathEscapesScope
	}
	// Matched with the exact same regex used below to strip the suffix —
	// checking only the looser conflictMarker substring here let a file that
	// merely contains ".sync-conflict-" (but doesn't match Syncthing's real
	// suffix format) pass this guard and then silently no-op the rename
	// (ReplaceAllString leaves the name untouched), reporting success without
	// having done anything.
	if !conflictSuffixRe.MatchString(filepath.Base(conflictAbs)) {
		return errors.New("sync: not a conflict file")
	}

	// Whichever side loses is archived into .stversions as a version of the
	// original file instead of being destroyed — the same fail-safe
	// guarantee ArchiveBeforeWrite gives every other destructive write: if
	// archiving fails, nothing is changed. Unlike ArchiveBeforeWrite this
	// also runs for a paused folder: resolving is always a deliberate local
	// action, and the loser is just as unrecoverable either way.
	// The admin's retention rule, like every other archive (the folder's
	// own VersionsToKeep is ignored since retention.Policy).
	keep := s.EffectivePolicy(ownerUserID).KeepPerFile
	if keep <= 0 {
		keep = defaultVersionsToKeep
	}
	conflictRel, err := filepath.Rel(absFolderPath, conflictAbs)
	if err != nil {
		return err
	}
	originalRel := conflictSuffixRe.ReplaceAllString(conflictRel, "")
	original := filepath.Join(absFolderPath, originalRel)
	// Copies with exactly these bytes (the same conflict, detected on two
	// devices): once this one is kept or archived they hold nothing more.
	duplicates := identicalConflictCopies(conflictAbs)
	dropDuplicates := func() {
		for _, d := range duplicates {
			if err := os.Remove(d); err != nil && !errors.Is(err, fs.ErrNotExist) {
				log.Printf("sync: removing duplicate conflict copy %s: %v", d, err)
			}
		}
	}

	switch action {
	case ConflictActionKeep:
		if err := archiveOneFile(absFolderPath, originalRel, keep); err != nil {
			return fmt.Errorf("%w: %v", ErrArchiveFailed, err)
		}
		if err := os.Rename(conflictAbs, original); err != nil {
			return err
		}
		dropDuplicates()
		s.audit(ownerUserID, AuditConflictKeep, folderTarget(folder), filepath.ToSlash(originalRel))
		return nil
	case ConflictActionDiscard:
		if err := archiveOneFileAs(absFolderPath, conflictRel, originalRel, keep); err != nil {
			return fmt.Errorf("%w: %v", ErrArchiveFailed, err)
		}
		dropDuplicates()
		s.audit(ownerUserID, AuditConflictDrop, folderTarget(folder), filepath.ToSlash(originalRel))
		return nil
	default:
		return errors.New("sync: invalid conflict action")
	}
}

// FileVersion is one retained old version of a file, translated from
// Syncthing's own versioning vocabulary.
type FileVersion struct {
	VersionTime time.Time `json:"versionTime"`
	ModTime     time.Time `json:"modTime"`
	Size        int64     `json:"size"`
}

// ListVersions returns every retained old version within folderID, keyed by
// path relative to the folder root — empty until at least one file has been
// edited or deleted since the folder's versioning was enabled (see
// defaultVersioning in stclient.go).
func (s *Service) ListVersions(ctx context.Context, ownerUserID uint, folderID string) (map[string][]FileVersion, error) {
	folder, err := s.GetFolder(ownerUserID, folderID)
	if err != nil {
		return nil, err
	}
	raw, err := s.st.listVersions(ctx, folder.STFolderID)
	if err != nil {
		return nil, err
	}

	versions := make(map[string][]FileVersion, len(raw))
	for path, vs := range raw {
		converted := make([]FileVersion, len(vs))
		for i, v := range vs {
			converted[i] = FileVersion{VersionTime: v.VersionTime, ModTime: v.ModTime, Size: v.Size}
		}
		sortVersionsNewestFirst(converted)
		versions[path] = converted
	}
	return versions, nil
}

// sortVersionsNewestFirst orders one file's versions by when they were
// taken, newest first. Syncthing returns them in directory order, which
// showed e.g. 14:08, 14:02, 14:10 — useless when picking one to restore.
func sortVersionsNewestFirst(vs []FileVersion) {
	sort.SliceStable(vs, func(i, j int) bool {
		return vs[i].VersionTime.After(vs[j].VersionTime)
	})
}

// RestoreVersion asks Syncthing to restore path (relative to the folder
// root, as ListVersions returned it) to the version taken at versionTime.
func (s *Service) RestoreVersion(ctx context.Context, ownerUserID uint, folderID, path string, versionTime time.Time) error {
	if folderID == HomeFolderID {
		// Outside any synced folder: no Syncthing to ask (hometrash.go).
		return s.restoreVersionOnDisk(ownerUserID, folderID, path, versionTime)
	}
	folder, err := s.GetFolder(ownerUserID, folderID)
	if err != nil {
		return err
	}
	if folder.Paused {
		return s.restoreVersionOnDisk(ownerUserID, folderID, path, versionTime)
	}
	if err := s.st.restoreVersion(ctx, folder.STFolderID, path, versionTime); err != nil {
		return err
	}
	s.audit(ownerUserID, AuditVersionRestore, folderTarget(folder),
		path+" @ "+versionTime.UTC().Format(time.RFC3339))
	return nil
}
