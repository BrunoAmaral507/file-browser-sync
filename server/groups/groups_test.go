package groups

import (
	"errors"
	"testing"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
)

type memBackend struct {
	next uint
	m    map[uint]*Group
}

func (b *memBackend) All() ([]*Group, error) {
	out := []*Group{}
	for _, g := range b.m {
		c := *g
		out = append(out, &c)
	}
	return out, nil
}

func (b *memBackend) ByOwner(owner uint) ([]*Group, error) {
	out := []*Group{}
	for _, g := range b.m {
		if g.OwnerUserID == owner {
			c := *g
			out = append(out, &c)
		}
	}
	return out, nil
}

func (b *memBackend) Get(id uint) (*Group, error) {
	g, ok := b.m[id]
	if !ok {
		return nil, fberrors.ErrNotExist
	}
	c := *g
	return &c, nil
}

func (b *memBackend) Save(g *Group) error {
	if g.ID == 0 {
		b.next++
		g.ID = b.next
	}
	c := *g
	b.m[g.ID] = &c
	return nil
}

func (b *memBackend) Delete(id uint) error {
	if _, ok := b.m[id]; !ok {
		return fberrors.ErrNotExist
	}
	delete(b.m, id)
	return nil
}

func newStore() *Storage { return NewStorage(&memBackend{m: map[uint]*Group{}}) }

func TestNamesAreUniquePerOwnerAndMembersAreClean(t *testing.T) {
	s := newStore()
	a := &Group{OwnerUserID: 1, Name: "  Amigos ", Members: []uint{2, 3, 2, 1, 0}}
	if err := s.Save(a); err != nil {
		t.Fatal(err)
	}
	if a.Name != "Amigos" || len(a.Members) != 2 {
		t.Fatalf("want trimmed name and members [2 3], got %q %v", a.Name, a.Members)
	}
	if err := s.Save(&Group{OwnerUserID: 1, Name: "amigos"}); !errors.Is(err, ErrNameTaken) {
		t.Fatalf("same owner, same name: want ErrNameTaken, got %v", err)
	}
	if err := s.Save(&Group{OwnerUserID: 4, Name: "Amigos"}); err != nil {
		t.Fatalf("another owner may reuse the name: %v", err)
	}
	if err := s.Save(&Group{OwnerUserID: 1, Name: "  "}); !errors.Is(err, ErrBadName) {
		t.Fatalf("empty name: want ErrBadName, got %v", err)
	}
	// Renaming a group to its own name is not a clash.
	a.Name = "Amigos"
	if err := s.Save(a); err != nil {
		t.Fatal(err)
	}
}

func TestForUserAndForgetUser(t *testing.T) {
	s := newStore()
	amigos := &Group{OwnerUserID: 1, Name: "Amigos", Members: []uint{2, 3}}
	trabalho := &Group{OwnerUserID: 2, Name: "Trabalho", Members: []uint{1}}
	_ = s.Save(amigos)
	_ = s.Save(trabalho)

	mine, _ := s.ForUser(3)
	if len(mine) != 1 || mine[0].Name != "Amigos" {
		t.Fatalf("user 3 is only in Amigos, got %v", mine)
	}
	ids, _ := s.IDsWithMember(1)
	if len(ids) != 1 || ids[0] != trabalho.ID {
		t.Fatalf("user 1 is a member of Trabalho only (owner of Amigos), got %v", ids)
	}

	deleted, err := s.ForgetUser(2)
	if err != nil {
		t.Fatal(err)
	}
	if len(deleted) != 1 || deleted[0] != trabalho.ID {
		t.Fatalf("user 2's own group goes, got %v", deleted)
	}
	g, _ := s.Get(amigos.ID)
	if g.HasMember(2) || !g.HasMember(3) {
		t.Fatalf("user 2 leaves Amigos, 3 stays: %v", g.Members)
	}
}
