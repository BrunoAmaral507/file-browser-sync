package bolt

import (
	"errors"

	"github.com/asdine/storm/v3"
	"github.com/asdine/storm/v3/q"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

type syncBackend struct {
	db *storm.DB
}

func (s syncBackend) FoldersByOwner(ownerUserID uint) ([]*fbsync.SyncFolder, error) {
	// Initialized non-nil: storm.ErrNotFound (or simply finding zero rows)
	// leaves v untouched, and a nil slice marshals to JSON `null` instead of
	// `[]` — every API client casting the response to a list array breaks.
	v := []*fbsync.SyncFolder{}
	err := s.db.Select(q.Eq("OwnerUserID", ownerUserID)).Find(&v)
	if errors.Is(err, storm.ErrNotFound) {
		return v, nil
	}
	return v, err
}

func (s syncBackend) AllFolders() ([]*fbsync.SyncFolder, error) {
	var v []*fbsync.SyncFolder
	return v, s.db.All(&v)
}

func (s syncBackend) AllDevices() ([]*fbsync.DeviceLink, error) {
	var v []*fbsync.DeviceLink
	return v, s.db.All(&v)
}

func (s syncBackend) GetFolder(id string) (*fbsync.SyncFolder, error) {
	var v fbsync.SyncFolder
	err := s.db.One("ID", id, &v)
	if errors.Is(err, storm.ErrNotFound) {
		return nil, fberrors.ErrNotExist
	}
	return &v, err
}

func (s syncBackend) SaveFolder(f *fbsync.SyncFolder) error {
	return s.db.Save(f)
}

func (s syncBackend) DeleteFolder(id string) error {
	err := s.db.DeleteStruct(&fbsync.SyncFolder{ID: id})
	if errors.Is(err, storm.ErrNotFound) {
		return nil
	}
	return err
}

func (s syncBackend) DevicesByOwner(ownerUserID uint) ([]*fbsync.DeviceLink, error) {
	// See FoldersByOwner above for why this must not stay a nil slice.
	v := []*fbsync.DeviceLink{}
	err := s.db.Select(q.Eq("OwnerUserID", ownerUserID)).Find(&v)
	if errors.Is(err, storm.ErrNotFound) {
		return v, nil
	}
	return v, err
}

func (s syncBackend) GetDevice(id string) (*fbsync.DeviceLink, error) {
	var v fbsync.DeviceLink
	err := s.db.One("ID", id, &v)
	if errors.Is(err, storm.ErrNotFound) {
		return nil, fberrors.ErrNotExist
	}
	return &v, err
}

func (s syncBackend) SaveDevice(d *fbsync.DeviceLink) error {
	return s.db.Save(d)
}

func (s syncBackend) DeleteDevice(id string) error {
	err := s.db.DeleteStruct(&fbsync.DeviceLink{ID: id})
	if errors.Is(err, storm.ErrNotFound) {
		return nil
	}
	return err
}

func (s syncBackend) SavePairingToken(t *fbsync.PairingToken) error {
	return s.db.Save(t)
}

func (s syncBackend) GetPairingToken(code string) (*fbsync.PairingToken, error) {
	var v fbsync.PairingToken
	err := s.db.One("Code", code, &v)
	if errors.Is(err, storm.ErrNotFound) {
		return nil, fberrors.ErrNotExist
	}
	return &v, err
}

func (s syncBackend) DeletePairingToken(code string) error {
	err := s.db.DeleteStruct(&fbsync.PairingToken{Code: code})
	if errors.Is(err, storm.ErrNotFound) {
		return nil
	}
	return err
}

func (s syncBackend) SaveAudit(e *fbsync.AuditEntry) error {
	return s.db.Save(e)
}

func (s syncBackend) RecentAudit(ownerUserID *uint, limit int) ([]*fbsync.AuditEntry, error) {
	// Non-nil for the same JSON `[]` reason as FoldersByOwner.
	v := []*fbsync.AuditEntry{}
	var query storm.Query
	if ownerUserID != nil {
		query = s.db.Select(q.Eq("OwnerUserID", *ownerUserID))
	} else {
		query = s.db.Select()
	}
	err := query.OrderBy("ID").Reverse().Limit(limit).Find(&v)
	if errors.Is(err, storm.ErrNotFound) {
		return v, nil
	}
	return v, err
}

func (s syncBackend) PruneAudit(keep int) error {
	total, err := s.db.Count(&fbsync.AuditEntry{})
	if err != nil || total <= keep {
		return err
	}
	err = s.db.Select().OrderBy("ID").Limit(total - keep).Delete(&fbsync.AuditEntry{})
	if errors.Is(err, storm.ErrNotFound) {
		return nil
	}
	return err
}
