package sync_test

import (
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/asdine/storm/v3"

	"github.com/brunoamaral507/file-browser-sync/server/storage/bolt"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// Regression: ConsumePairingToken used to read-check-write a PairingToken
// with no locking — two concurrent calls with the same code could both read
// Used=false before either wrote it back, both succeeding and breaking the
// single-use guarantee the (unauthenticated) pairing endpoint depends on.
func TestConsumePairingTokenIsSingleUseUnderConcurrency(t *testing.T) {
	db, err := storm.Open(filepath.Join(t.TempDir(), "db"))
	if err != nil {
		t.Fatalf("storm.Open: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })

	st, err := bolt.NewStorage(db)
	if err != nil {
		t.Fatalf("bolt.NewStorage: %v", err)
	}

	user := &users.User{Username: "u", Password: "pw", Scope: "."}
	if err := st.Users.Save(user); err != nil {
		t.Fatalf("saving user: %v", err)
	}

	token, err := st.Sync.ForUser(user.ID).IssuePairingToken(5 * time.Minute)
	if err != nil {
		t.Fatalf("IssuePairingToken: %v", err)
	}

	const attempts = 20
	var wg sync.WaitGroup
	successes := make(chan uint, attempts)
	for range attempts {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if ownerID, err := st.Sync.ConsumePairingToken(token.Code); err == nil {
				successes <- ownerID
			}
		}()
	}
	wg.Wait()
	close(successes)

	count := 0
	for range successes {
		count++
	}
	if count != 1 {
		t.Errorf("VULNERABLE: %d of %d concurrent calls with the same code succeeded, want exactly 1", count, attempts)
	}
}
