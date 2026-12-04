package quota

import (
	"errors"
	"testing"
	"time"

	"github.com/spf13/afero"
)

func writeFile(t *testing.T, fs afero.Fs, path string, size int) {
	t.Helper()
	if err := afero.WriteFile(fs, path, make([]byte, size), 0o644); err != nil {
		t.Fatalf("failed to write %s: %v", path, err)
	}
}

func TestPathSizeSumsRegularFilesRecursively(t *testing.T) {
	fs := afero.NewMemMapFs()
	writeFile(t, fs, "/a.txt", 100)
	writeFile(t, fs, "/dir/b.txt", 250)
	writeFile(t, fs, "/dir/nested/c.txt", 10)

	got, err := PathSize(fs, "/")
	if err != nil {
		t.Fatalf("PathSize: %v", err)
	}
	if want := int64(360); got != want {
		t.Errorf("PathSize(/) = %d, want %d", got, want)
	}

	got, err = PathSize(fs, "/dir")
	if err != nil {
		t.Fatalf("PathSize: %v", err)
	}
	if want := int64(260); got != want {
		t.Errorf("PathSize(/dir) = %d, want %d", got, want)
	}
}

func TestUsageCachesUntilInvalidated(t *testing.T) {
	const userID = uint(1)
	fs := afero.NewMemMapFs()
	writeFile(t, fs, "/a.txt", 100)

	got, err := Usage(userID, fs)
	if err != nil {
		t.Fatalf("Usage: %v", err)
	}
	if got != 100 {
		t.Fatalf("Usage = %d, want 100", got)
	}

	// Grow the tree without invalidating: the cached figure must still be
	// returned, otherwise every quota check would re-walk the filesystem.
	writeFile(t, fs, "/b.txt", 900)
	got, err = Usage(userID, fs)
	if err != nil {
		t.Fatalf("Usage: %v", err)
	}
	if got != 100 {
		t.Errorf("Usage before invalidation = %d, want cached 100", got)
	}

	Invalidate(userID)
	got, err = Usage(userID, fs)
	if err != nil {
		t.Fatalf("Usage: %v", err)
	}
	if got != 1000 {
		t.Errorf("Usage after invalidation = %d, want 1000", got)
	}
}

func TestUsageRecomputesAfterCacheExpires(t *testing.T) {
	const userID = uint(2)
	fs := afero.NewMemMapFs()
	writeFile(t, fs, "/a.txt", 100)

	if _, err := Usage(userID, fs); err != nil {
		t.Fatalf("Usage: %v", err)
	}

	// Force the cached entry to look stale instead of sleeping cacheTTL.
	mu.Lock()
	c := byKey[userID]
	c.computedAt = time.Now().Add(-cacheTTL - time.Second)
	byKey[userID] = c
	mu.Unlock()

	writeFile(t, fs, "/b.txt", 50)
	got, err := Usage(userID, fs)
	if err != nil {
		t.Fatalf("Usage: %v", err)
	}
	if got != 150 {
		t.Errorf("Usage after TTL expiry = %d, want 150", got)
	}
}

func TestCheckBeforeWrite(t *testing.T) {
	const userID = uint(3)
	fs := afero.NewMemMapFs()
	writeFile(t, fs, "/existing.txt", 900)
	Invalidate(userID)

	t.Run("unlimited quota always allowed", func(t *testing.T) {
		release, err := CheckBeforeWrite(userID, fs, 0, 1<<40)
		defer release()
		if err != nil {
			t.Errorf("expected unlimited quota to allow any size, got %v", err)
		}
	})

	t.Run("fits within remaining quota", func(t *testing.T) {
		release, err := CheckBeforeWrite(userID, fs, 1000, 100)
		if err != nil {
			t.Errorf("expected write to fit (900 used + 100 <= 1000), got %v", err)
		}
		release() // as if the write finished — frees the reservation for the next subtest
	})

	t.Run("exceeds quota", func(t *testing.T) {
		_, err := CheckBeforeWrite(userID, fs, 1000, 200)
		if !errors.Is(err, ErrQuotaExceeded) {
			t.Errorf("VULNERABLE: expected ErrQuotaExceeded (900 used + 200 > 1000), got %v", err)
		}
		// The numbers the web shows ("needs 200 B, 100 B free").
		var exceeded *ExceededError
		if !errors.As(err, &exceeded) || exceeded.Needed != 200 || exceeded.Available != 100 || exceeded.Quota != 1000 {
			t.Errorf("ExceededError = %+v, want needed 200, available 100, quota 1000", exceeded)
		}
	})

	t.Run("non-positive incoming bytes always allowed", func(t *testing.T) {
		release, err := CheckBeforeWrite(userID, fs, 1000, 0)
		defer release()
		if err != nil {
			t.Errorf("expected 0 incoming bytes to be allowed, got %v", err)
		}
		release2, err := CheckBeforeWrite(userID, fs, 1000, -500)
		defer release2()
		if err != nil {
			t.Errorf("expected negative incoming bytes (net shrink) to be allowed, got %v", err)
		}
	})
}

// Regression: CheckBeforeWrite used to be pure check-then-act against a
// cached usage figure, with nothing accounting for a write already
// approved but not yet reflected in that cache — N concurrent uploads each
// individually under the limit could all pass the check and together blow
// through the quota. The returned release closure now reserves the bytes
// until called; this asserts a second check against the same near-full
// quota is rejected while the first reservation is still outstanding, and
// succeeds again once it's released (the write "finished").
func TestCheckBeforeWriteReservesUntilReleased(t *testing.T) {
	const userID = uint(4)
	fs := afero.NewMemMapFs()
	writeFile(t, fs, "/existing.txt", 900)
	Invalidate(userID)

	release, err := CheckBeforeWrite(userID, fs, 1000, 90)
	if err != nil {
		t.Fatalf("first check (900 used + 90 <= 1000): %v", err)
	}

	if _, err := CheckBeforeWrite(userID, fs, 1000, 90); !errors.Is(err, ErrQuotaExceeded) {
		t.Errorf("VULNERABLE: second concurrent check (900 used + 90 reserved + 90 > 1000) "+
			"= %v, want ErrQuotaExceeded", err)
	}

	release()

	if _, err := CheckBeforeWrite(userID, fs, 1000, 90); err != nil {
		t.Errorf("expected room again after the first reservation was released, got %v", err)
	}
}

func TestReleaseReservationIsSafeToCallWithoutAPriorCheck(t *testing.T) {
	// ReleaseReservation is called unconditionally from tus_handlers.go's
	// upload-eviction path even when no reservation exists for that
	// user/size combination (e.g. an upload that already completed
	// normally, or one made under an unlimited/zero-byte quota that never
	// reserved anything) — must never panic or go negative.
	ReleaseReservation(uint(5), 100)
	ReleaseReservation(uint(5), 0)
	ReleaseReservation(uint(5), -1)
}

func TestUsageLeavesVersionsOutWhenTheHookSaysSo(t *testing.T) {
	fs := afero.NewMemMapFs()
	writeFile(t, fs, "/docs/a.txt", 100)
	writeFile(t, fs, "/docs/.stversions/a~20261017-120000.txt", 900)

	const userID = 4242
	excluded := false
	ExcludeVersionsFor = func(id uint) bool { return id == userID && excluded }
	t.Cleanup(func() { ExcludeVersionsFor = nil; Invalidate(userID) })

	Invalidate(userID)
	if got, _ := Usage(userID, fs); got != 1000 {
		t.Errorf("versions counted: usage = %d, want 1000", got)
	}

	excluded = true
	Invalidate(userID)
	if got, _ := Usage(userID, fs); got != 100 {
		t.Errorf("versions excluded: usage = %d, want 100", got)
	}
}
