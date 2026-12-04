package bolt

import (
	"errors"

	"github.com/asdine/storm/v3"
	"github.com/asdine/storm/v3/q"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
)

type grantsBackend struct {
	db *storm.DB
}

func (b grantsBackend) All() ([]*grants.Grant, error) {
	v := []*grants.Grant{}
	err := b.db.All(&v)
	if errors.Is(err, storm.ErrNotFound) {
		return []*grants.Grant{}, nil
	}
	return v, err
}

func (b grantsBackend) ByOwner(ownerUserID uint) ([]*grants.Grant, error) {
	v := []*grants.Grant{}
	err := b.db.Select(q.Eq("OwnerUserID", ownerUserID)).Find(&v)
	if errors.Is(err, storm.ErrNotFound) {
		return []*grants.Grant{}, nil
	}
	return v, err
}

func (b grantsBackend) Get(id uint) (*grants.Grant, error) {
	var g grants.Grant
	err := b.db.One("ID", id, &g)
	if errors.Is(err, storm.ErrNotFound) {
		return nil, fberrors.ErrNotExist
	}
	return &g, err
}

func (b grantsBackend) Save(g *grants.Grant) error { return b.db.Save(g) }

func (b grantsBackend) Delete(id uint) error {
	err := b.db.DeleteStruct(&grants.Grant{ID: id})
	if errors.Is(err, storm.ErrNotFound) {
		return fberrors.ErrNotExist
	}
	return err
}
