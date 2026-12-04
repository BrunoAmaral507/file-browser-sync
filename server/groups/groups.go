// Package groups holds the groups people create to share folders with
// several users at once ("Amigos": B and C) — made by any user allowed to
// share, not only the admin, ownCloud style. A group belongs to the user
// who created it; its members are other users (never the owner).
package groups

import (
	"errors"
	"slices"
	"strings"
	"sync/atomic"
	"time"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
)

// Group is a named list of users, owned by the user who created it.
type Group struct {
	ID          uint      `json:"id" storm:"id,increment"`
	OwnerUserID uint      `json:"ownerUserId" storm:"index"`
	Name        string    `json:"name"`
	Members     []uint    `json:"members"`
	CreatedAt   time.Time `json:"createdAt"`
}

// MaxNameLength keeps names readable in lists and menus.
const MaxNameLength = 60

var (
	// ErrNameTaken: the same owner already has a group with this name
	// (case-insensitive). Different owners may reuse a name.
	ErrNameTaken = errors.New("group name already in use")
	// ErrBadName: empty or too long.
	ErrBadName = errors.New("invalid group name")
)

// HasMember reports whether userID is in the group (the owner is not a
// member of their own group).
func (g *Group) HasMember(userID uint) bool {
	return slices.Contains(g.Members, userID)
}

// normalize trims the name and drops duplicate members and the owner.
func (g *Group) normalize() error {
	g.Name = strings.TrimSpace(g.Name)
	if g.Name == "" || len([]rune(g.Name)) > MaxNameLength {
		return ErrBadName
	}
	seen := map[uint]bool{g.OwnerUserID: true}
	members := make([]uint, 0, len(g.Members))
	for _, m := range g.Members {
		if m == 0 || seen[m] {
			continue
		}
		seen[m] = true
		members = append(members, m)
	}
	g.Members = members
	return nil
}

// StorageBackend is implemented by the database layer.
type StorageBackend interface {
	All() ([]*Group, error)
	ByOwner(ownerUserID uint) ([]*Group, error)
	Get(id uint) (*Group, error)
	Save(g *Group) error
	Delete(id uint) error
}

// Storage adds the rules the database layer does not know.
// Version counts the changes made here. Anything that derives a cached
// answer from these records (the mount list the web asks for on every
// listing, http/mounts.go) compares it instead of guessing which call
// sites to invalidate from — a path that forgets to is a stale answer
// nobody notices.
var Version atomic.Uint64

func bumpVersion() { Version.Add(1) }

type Storage struct {
	back StorageBackend
}

func NewStorage(back StorageBackend) *Storage { return &Storage{back: back} }

func (s *Storage) Get(id uint) (*Group, error) { return s.back.Get(id) }

func (s *Storage) All() ([]*Group, error) { return s.back.All() }

// ForUser lists the groups userID created plus the ones they belong to.
func (s *Storage) ForUser(userID uint) ([]*Group, error) {
	all, err := s.back.All()
	if err != nil {
		return nil, err
	}
	out := []*Group{}
	for _, g := range all {
		if g.OwnerUserID == userID || g.HasMember(userID) {
			out = append(out, g)
		}
	}
	return out, nil
}

// IDsWithMember lists the groups userID is a member of — what a share made
// to a group is checked against.
func (s *Storage) IDsWithMember(userID uint) ([]uint, error) {
	all, err := s.back.All()
	if err != nil {
		return nil, err
	}
	ids := []uint{}
	for _, g := range all {
		if g.HasMember(userID) {
			ids = append(ids, g.ID)
		}
	}
	return ids, nil
}

// Save validates and stores g (a new one when ID is 0).
func (s *Storage) Save(g *Group) error {
	defer bumpVersion()
	if err := g.normalize(); err != nil {
		return err
	}
	mine, err := s.back.ByOwner(g.OwnerUserID)
	if err != nil {
		return err
	}
	for _, other := range mine {
		if other.ID != g.ID && strings.EqualFold(other.Name, g.Name) {
			return ErrNameTaken
		}
	}
	if g.CreatedAt.IsZero() {
		g.CreatedAt = time.Now()
	}
	return s.back.Save(g)
}

func (s *Storage) Delete(id uint) error {
	defer bumpVersion()
	err := s.back.Delete(id)
	if errors.Is(err, fberrors.ErrNotExist) {
		return nil
	}
	return err
}

// ForgetUser runs when a user is deleted: their groups go, and they leave
// every group they were in. Returns the IDs of the groups deleted.
func (s *Storage) ForgetUser(userID uint) ([]uint, error) {
	defer bumpVersion()
	all, err := s.back.All()
	if err != nil {
		return nil, err
	}
	deleted := []uint{}
	var errs error
	for _, g := range all {
		switch {
		case g.OwnerUserID == userID:
			errs = errors.Join(errs, s.back.Delete(g.ID))
			deleted = append(deleted, g.ID)
		case g.HasMember(userID):
			g.Members = slices.DeleteFunc(g.Members, func(m uint) bool { return m == userID })
			errs = errors.Join(errs, s.back.Save(g))
		}
	}
	return deleted, errs
}
