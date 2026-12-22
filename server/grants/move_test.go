package grants

import (
	"slices"
	"testing"
)

type memBackend struct{ list []*Grant }

func (m *memBackend) All() ([]*Grant, error)         { return m.list, nil }
func (m *memBackend) ByOwner(uint) ([]*Grant, error) { return m.list, nil }
func (m *memBackend) Get(uint) (*Grant, error)       { return m.list[0], nil }
func (m *memBackend) Save(*Grant) error              { return nil }
func (m *memBackend) Delete(uint) error              { return nil }

func TestMoveSyncedKeepsTheNameRecipientsKnew(t *testing.T) {
	dir := &Grant{Path: "/Casa/Fotos", IsDir: true}
	s := NewStorage(&memBackend{list: []*Grant{dir}})
	for _, c := range []struct {
		move     func(uint, string, string) error
		from, to string
		want     []string
	}{
		{s.MoveSynced, "/Casa", "/Lar", nil}, // still shown as "Fotos"
		{s.MoveSynced, "/Lar/Fotos", "/Lar/Album", []string{"Fotos"}},
		{s.MoveSynced, "/Lar/Fotos", "/Lar/Album", []string{"Fotos"}}, // run again
		{s.MoveSynced, "/Lar/Album", "/Fotos", []string{"Album"}},
		{s.Move, "/Fotos", "/Outra", []string{"Album"}},
	} {
		if err := c.move(1, c.from, c.to); err != nil || !slices.Equal(dir.FormerNames, c.want) {
			t.Errorf("%s → %s: %v (%v), want %v", c.from, c.to, dir.FormerNames, err, c.want)
		}
	}
}
