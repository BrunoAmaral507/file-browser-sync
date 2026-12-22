package sync

import (
	"sync"
	"time"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
)

// StorageBackend is the interface to implement for a sync domain storage.
type StorageBackend interface {
	// Folders
	FoldersByOwner(ownerUserID uint) ([]*SyncFolder, error)
	AllFolders() ([]*SyncFolder, error)
	GetFolder(id string) (*SyncFolder, error)
	SaveFolder(f *SyncFolder) error
	DeleteFolder(id string) error

	// Devices
	DevicesByOwner(ownerUserID uint) ([]*DeviceLink, error)
	AllDevices() ([]*DeviceLink, error)
	GetDevice(id string) (*DeviceLink, error)
	SaveDevice(d *DeviceLink) error
	DeleteDevice(id string) error

	// Pairing tokens
	SavePairingToken(t *PairingToken) error
	GetPairingToken(code string) (*PairingToken, error)
	DeletePairingToken(code string) error

	// Audit log (see audit.go). RecentAudit returns newest first; a nil
	// owner means every owner.
	SaveAudit(e *AuditEntry) error
	RecentAudit(ownerUserID *uint, limit int) ([]*AuditEntry, error)
	PruneAudit(keep int) error
}

// Storage wraps a StorageBackend with the sync domain's own invariants: every
// read/write is scoped to one owner, so a handler can never forget the
// filter that keeps one user's sync folders/devices from leaking into
// another's (the single-tenant equivalent of a tenant-isolation guarantee).
type Storage struct {
	back StorageBackend

	// pairingMu serializes ConsumePairingToken — without it, two concurrent
	// calls with the same code (a duplicate click, a client retry) can both
	// read Used=false before either writes it back, both succeeding and
	// breaking the single-use guarantee the pairing flow depends on. The
	// unauthenticated pairing endpoint (POST /api/sync/devices/pair) makes
	// this reachable without any other layer of protection.
	pairingMu sync.Mutex

	// folderMu makes UpdateFolder's read-change-save one step.
	folderMu sync.Mutex
}

// NewStorage creates a sync domain storage from a backend.
func NewStorage(back StorageBackend) *Storage {
	return &Storage{back: back}
}

// ForUser returns a UserScoped handle: the only way callers outside this
// package read or write sync data, so ownership can never be forgotten.
func (s *Storage) ForUser(userID uint) *UserScoped {
	return &UserScoped{userID: userID, back: s.back, folderMu: &s.folderMu}
}

// UserScoped is a Storage handle bound to one owner. GetFolder/GetDevice
// verify ownership internally and return fberrors.ErrNotExist for anything
// belonging to someone else, rather than exposing existence.
type UserScoped struct {
	userID   uint
	back     StorageBackend
	folderMu *sync.Mutex
}

func (u *UserScoped) ListFolders() ([]*SyncFolder, error) {
	return u.back.FoldersByOwner(u.userID)
}

func (u *UserScoped) GetFolder(id string) (*SyncFolder, error) {
	f, err := u.back.GetFolder(id)
	if err != nil {
		return nil, err
	}
	if f.OwnerUserID != u.userID {
		return nil, fberrors.ErrNotExist
	}
	return f, nil
}

func (u *UserScoped) SaveFolder(f *SyncFolder) error {
	f.OwnerUserID = u.userID
	return u.back.SaveFolder(f)
}

// UpdateFolder applies change to the folder as it is stored now, and leaves
// the result in f. f may be minutes old (a monitor waiting on a slow
// Syncthing): saving it whole undid a pause made meanwhile, or brought back a
// folder that had just been removed.
func (u *UserScoped) UpdateFolder(f *SyncFolder, change func(*SyncFolder)) error {
	u.folderMu.Lock()
	defer u.folderMu.Unlock()
	now, err := u.GetFolder(f.ID)
	if err != nil {
		return err
	}
	change(now)
	if err := u.back.SaveFolder(now); err != nil {
		return err
	}
	*f = *now
	return nil
}

func (u *UserScoped) DeleteFolder(id string) error {
	u.folderMu.Lock()
	defer u.folderMu.Unlock()
	if _, err := u.GetFolder(id); err != nil {
		return err
	}
	return u.back.DeleteFolder(id)
}

func (u *UserScoped) ListDevices() ([]*DeviceLink, error) {
	return u.back.DevicesByOwner(u.userID)
}

func (u *UserScoped) GetDevice(id string) (*DeviceLink, error) {
	d, err := u.back.GetDevice(id)
	if err != nil {
		return nil, err
	}
	if d.OwnerUserID != u.userID {
		return nil, fberrors.ErrNotExist
	}
	return d, nil
}

func (u *UserScoped) SaveDevice(d *DeviceLink) error {
	d.OwnerUserID = u.userID
	return u.back.SaveDevice(d)
}

func (u *UserScoped) DeleteDevice(id string) error {
	if _, err := u.GetDevice(id); err != nil {
		return err
	}
	return u.back.DeleteDevice(id)
}

// IssuePairingToken creates a short-lived, single-use pairing code for this
// owner.
func (u *UserScoped) IssuePairingToken(ttl time.Duration) (*PairingToken, error) {
	code, err := randomPairingCode()
	if err != nil {
		return nil, err
	}
	t := &PairingToken{
		Code:        code,
		OwnerUserID: u.userID,
		ExpiresAt:   time.Now().Add(ttl),
	}
	if err := u.back.SavePairingToken(t); err != nil {
		return nil, err
	}
	return t, nil
}

// ConsumePairingToken validates and marks a pairing code used, returning the
// owner it was issued to. It fails closed: expired, already-used, or
// belonging to nobody all report the same generic error, so a guess doesn't
// distinguish "wrong code" from "expired code".
func (s *Storage) ConsumePairingToken(code string) (uint, error) {
	s.pairingMu.Lock()
	defer s.pairingMu.Unlock()

	t, err := s.back.GetPairingToken(NormalizePairingCode(code))
	if err != nil {
		return 0, fberrors.ErrNotExist
	}
	if t.Used || time.Now().After(t.ExpiresAt) {
		return 0, fberrors.ErrNotExist
	}
	t.Used = true
	if err := s.back.SavePairingToken(t); err != nil {
		return 0, err
	}
	return t.OwnerUserID, nil
}
