package share

import (
	"testing"
	"time"
)

type fakeBackend struct {
	StorageBackend
	links []*Link
}

func (b *fakeBackend) All() ([]*Link, error) { return append([]*Link(nil), b.links...), nil }

func (b *fakeBackend) Delete(hash string) error {
	for i, l := range b.links {
		if l.Hash == hash {
			b.links = append(b.links[:i:i], b.links[i+1:]...)
			return nil
		}
	}
	return nil
}

func TestExpiredLinksSideBySide(t *testing.T) {
	past, future := time.Now().Unix()-10, time.Now().Unix()+1000
	b := &fakeBackend{links: []*Link{
		{Hash: "a", Expire: past}, {Hash: "b", Expire: past}, {Hash: "c"},
		{Hash: "d", Expire: future}, {Hash: "e", Expire: past}, {Hash: "f", Expire: past},
	}}
	got, err := NewStorage(b).All()
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 || got[0].Hash != "c" || got[1].Hash != "d" || len(b.links) != 2 {
		t.Fatalf("got %d links, %d kept", len(got), len(b.links))
	}
}
