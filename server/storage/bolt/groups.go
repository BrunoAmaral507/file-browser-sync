package bolt

import (
	"errors"

	"github.com/asdine/storm/v3"
	"github.com/asdine/storm/v3/q"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/groups"
)

type groupsBackend struct {
	db *storm.DB
}

func (b groupsBackend) All() ([]*groups.Group, error) {
	v := []*groups.Group{}
	err := b.db.All(&v)
	if errors.Is(err, storm.ErrNotFound) {
		return []*groups.Group{}, nil
	}
	return v, err
}

func (b groupsBackend) ByOwner(ownerUserID uint) ([]*groups.Group, error) {
	v := []*groups.Group{}
	err := b.db.Select(q.Eq("OwnerUserID", ownerUserID)).Find(&v)
	if errors.Is(err, storm.ErrNotFound) {
		return []*groups.Group{}, nil
	}
	return v, err
}

func (b groupsBackend) Get(id uint) (*groups.Group, error) {
	var g groups.Group
	err := b.db.One("ID", id, &g)
	if errors.Is(err, storm.ErrNotFound) {
		return nil, fberrors.ErrNotExist
	}
	return &g, err
}

func (b groupsBackend) Save(g *groups.Group) error { return b.db.Save(g) }

func (b groupsBackend) Delete(id uint) error {
	err := b.db.DeleteStruct(&groups.Group{ID: id})
	if errors.Is(err, storm.ErrNotFound) {
		return fberrors.ErrNotExist
	}
	return err
}
