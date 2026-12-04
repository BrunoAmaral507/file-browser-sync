package bolt

import (
	"path/filepath"
	"testing"

	"github.com/asdine/storm/v3"

	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

func newTestSyncBackend(t *testing.T) syncBackend {
	t.Helper()
	db, err := storm.Open(filepath.Join(t.TempDir(), "sync.db"))
	if err != nil {
		t.Fatalf("failed to open db: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	return syncBackend{db: db}
}

func TestAuditRecentIsNewestFirstAndScopedByOwner(t *testing.T) {
	b := newTestSyncBackend(t)
	for i, owner := range []uint{1, 2, 1, 1} {
		if err := b.SaveAudit(&fbsync.AuditEntry{OwnerUserID: owner, Action: fbsync.AuditFolderCreate, Target: string(rune('a' + i))}); err != nil {
			t.Fatalf("SaveAudit: %v", err)
		}
	}

	owner := uint(1)
	mine, err := b.RecentAudit(&owner, 10)
	if err != nil {
		t.Fatalf("RecentAudit: %v", err)
	}
	if len(mine) != 3 {
		t.Fatalf("owner 1 sees %d entries, want 3", len(mine))
	}
	for _, e := range mine {
		if e.OwnerUserID != 1 {
			t.Errorf("VULNERABLE: owner 1 sees owner %d's entry %q", e.OwnerUserID, e.Target)
		}
	}
	if mine[0].Target != "d" || mine[2].Target != "a" {
		t.Errorf("order = %q..%q, want newest first (d..a)", mine[0].Target, mine[2].Target)
	}

	all, err := b.RecentAudit(nil, 2)
	if err != nil {
		t.Fatalf("RecentAudit(all): %v", err)
	}
	if len(all) != 2 || all[0].Target != "d" {
		t.Errorf("all/limit 2 = %+v, want the 2 newest", all)
	}

	empty, err := b.RecentAudit(func() *uint { v := uint(99); return &v }(), 10)
	if err != nil || empty == nil || len(empty) != 0 {
		t.Errorf("unknown owner = %v (err %v), want empty non-nil slice", empty, err)
	}
}

func TestAuditPruneKeepsNewest(t *testing.T) {
	b := newTestSyncBackend(t)
	for i := 0; i < 10; i++ {
		if err := b.SaveAudit(&fbsync.AuditEntry{OwnerUserID: 1, Action: fbsync.AuditFolderPause}); err != nil {
			t.Fatalf("SaveAudit: %v", err)
		}
	}
	if err := b.PruneAudit(4); err != nil {
		t.Fatalf("PruneAudit: %v", err)
	}
	left, err := b.RecentAudit(nil, 100)
	if err != nil {
		t.Fatalf("RecentAudit: %v", err)
	}
	if len(left) != 4 || left[len(left)-1].ID != 7 {
		ids := []int{}
		for _, e := range left {
			ids = append(ids, e.ID)
		}
		t.Errorf("after prune ids = %v, want the 4 newest (10..7)", ids)
	}
}
