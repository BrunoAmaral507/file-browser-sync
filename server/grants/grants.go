// Package grants holds what a user shared with another user or with a
// group ("Compartilhar com…", ownCloud style) — a folder or a single file
// of the owner's, with "read" (Pode ver) or "write" (Pode editar). Not the
// public links (package share): a grant appears in the recipient's
// "Compartilhado comigo" and is reached with their own login.
package grants

import (
	"errors"
	"path"
	"slices"
	"strings"
	"sync/atomic"
	"time"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
)

const (
	ModeRead  = "read"
	ModeWrite = "write"
)

// Grant is one item shared with one user or one group.
type Grant struct {
	ID          uint `json:"id" storm:"id,increment"`
	OwnerUserID uint `json:"ownerUserId" storm:"index"`
	// Path is relative to the owner's scope, "/"-separated, rooted
	// ("/Projetos/Viagem").
	Path           string    `json:"path" storm:"index"`
	IsDir          bool      `json:"isDir"`
	GranteeUserID  uint      `json:"granteeUserId,omitempty" storm:"index"`
	GranteeGroupID uint      `json:"granteeGroupId,omitempty" storm:"index"`
	Mode           string    `json:"mode"`
	CreatedAt      time.Time `json:"createdAt"`
	// FormerNames are the names the recipients knew a synced folder by
	// before its owner renamed it (MoveSynced). Never sent to a client.
	FormerNames []string `json:"formerNames,omitempty"`
}

var ErrInvalid = errors.New("invalid share")

// Name is what the recipient sees: the shared item's own name.
func (g *Grant) Name() string { return path.Base(g.Path) }

// CleanPath is the form every grant path is stored and compared in.
func CleanPath(p string) string {
	p = path.Clean("/" + strings.ReplaceAll(p, "\\", "/"))
	return p
}

func (g *Grant) validate() error {
	g.Path = CleanPath(g.Path)
	if g.Path == "/" || g.OwnerUserID == 0 {
		return ErrInvalid
	}
	if (g.GranteeUserID == 0) == (g.GranteeGroupID == 0) {
		return ErrInvalid // exactly one of user or group
	}
	if g.GranteeUserID == g.OwnerUserID {
		return ErrInvalid
	}
	if g.Mode != ModeRead && g.Mode != ModeWrite {
		return ErrInvalid
	}
	return nil
}

// Under reports whether p is the grant path or inside it.
func under(p, prefix string) bool {
	return p == prefix || strings.HasPrefix(p, prefix+"/")
}

type StorageBackend interface {
	All() ([]*Grant, error)
	ByOwner(ownerUserID uint) ([]*Grant, error)
	Get(id uint) (*Grant, error)
	Save(g *Grant) error
	Delete(id uint) error
}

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

func (s *Storage) Get(id uint) (*Grant, error) { return s.back.Get(id) }

func (s *Storage) ByOwner(ownerUserID uint) ([]*Grant, error) { return s.back.ByOwner(ownerUserID) }

// All is every grant on the server — for a pass that needs all owners at
// once (sharing.Reconcile), instead of one ByOwner call per folder.
func (s *Storage) All() ([]*Grant, error) { return s.back.All() }

// ForItem lists the grants on exactly this item of the owner's.
func (s *Storage) ForItem(ownerUserID uint, p string) ([]*Grant, error) {
	mine, err := s.back.ByOwner(ownerUserID)
	if err != nil {
		return nil, err
	}
	p = CleanPath(p)
	out := []*Grant{}
	for _, g := range mine {
		if g.Path == p {
			out = append(out, g)
		}
	}
	return out, nil
}

// ForRecipient lists what was shared with userID, directly or through one
// of groupIDs (the groups they are a member of).
func (s *Storage) ForRecipient(userID uint, groupIDs []uint) ([]*Grant, error) {
	all, err := s.back.All()
	if err != nil {
		return nil, err
	}
	inGroup := map[uint]bool{}
	for _, id := range groupIDs {
		inGroup[id] = true
	}
	out := []*Grant{}
	for _, g := range all {
		if g.OwnerUserID == userID {
			continue
		}
		if g.GranteeUserID == userID || (g.GranteeGroupID != 0 && inGroup[g.GranteeGroupID]) {
			out = append(out, g)
		}
	}
	return out, nil
}

// ForGroup lists what was shared with groupID.
func (s *Storage) ForGroup(groupID uint) ([]*Grant, error) {
	all, err := s.back.All()
	if err != nil {
		return nil, err
	}
	out := []*Grant{}
	for _, g := range all {
		if g.GranteeGroupID == groupID {
			out = append(out, g)
		}
	}
	return out, nil
}

// Save validates g; sharing the same item with the same user or group
// again changes the existing grant's mode instead of adding a second one.
func (s *Storage) Save(g *Grant) error {
	defer bumpVersion()
	if err := g.validate(); err != nil {
		return err
	}
	if g.ID == 0 {
		existing, err := s.ForItem(g.OwnerUserID, g.Path)
		if err != nil {
			return err
		}
		for _, e := range existing {
			if e.GranteeUserID == g.GranteeUserID && e.GranteeGroupID == g.GranteeGroupID {
				g.ID, g.CreatedAt, g.FormerNames = e.ID, e.CreatedAt, e.FormerNames
			}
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

// DeleteUnder drops the owner's grants on p and anything inside it (p was
// deleted).
func (s *Storage) DeleteUnder(ownerUserID uint, p string) error {
	defer bumpVersion()
	mine, err := s.back.ByOwner(ownerUserID)
	if err != nil {
		return err
	}
	p = CleanPath(p)
	var errs error
	for _, g := range mine {
		if under(g.Path, p) {
			errs = errors.Join(errs, s.Delete(g.ID))
		}
	}
	return errs
}

// Move follows a rename/move of from to to: grants on it or inside it keep
// pointing at the same files.
func (s *Storage) Move(ownerUserID uint, from, to string) error {
	return s.move(ownerUserID, from, to, false)
}

// MoveSynced is Move for a folder that syncs, or holds one that does: the
// recipients' phones still use the old name for a while, so it is kept in
// FormerNames.
func (s *Storage) MoveSynced(ownerUserID uint, from, to string) error {
	return s.move(ownerUserID, from, to, true)
}

func (s *Storage) move(ownerUserID uint, from, to string, keepName bool) error {
	defer bumpVersion()
	mine, err := s.back.ByOwner(ownerUserID)
	if err != nil {
		return err
	}
	from, to = CleanPath(from), CleanPath(to)
	var errs error
	for _, g := range mine {
		if under(g.Path, from) {
			old := g.Name()
			g.Path = to + strings.TrimPrefix(g.Path, from)
			if keepName && g.IsDir && g.Name() != old {
				g.FormerNames = append(g.FormerNames, old)
				g.FormerNames = slices.DeleteFunc(g.FormerNames, func(n string) bool { return n == g.Name() })
			}
			errs = errors.Join(errs, s.back.Save(g))
		}
	}
	return errs
}

// ForgetUser drops what userID shared and what was shared with them
// directly (their user was deleted).
func (s *Storage) ForgetUser(userID uint) error {
	defer bumpVersion()
	all, err := s.back.All()
	if err != nil {
		return err
	}
	var errs error
	for _, g := range all {
		if g.OwnerUserID == userID || g.GranteeUserID == userID {
			errs = errors.Join(errs, s.Delete(g.ID))
		}
	}
	return errs
}

// ForgetGroup drops what was shared with groupID (the group was deleted).
func (s *Storage) ForgetGroup(groupID uint) error {
	defer bumpVersion()
	all, err := s.back.All()
	if err != nil {
		return err
	}
	var errs error
	for _, g := range all {
		if g.GranteeGroupID == groupID {
			errs = errors.Join(errs, s.Delete(g.ID))
		}
	}
	return errs
}
