// Package quota tracks and enforces per-user storage limits.
//
// Enforcement is application-level, not filesystem-level: users' data lives
// on external disks of varying formats (see docs/decisoes/fork-e-sync.md in
// the project root), so native filesystem quotas (XFS project quota, ext4
// usrquota) cannot be relied on uniformly. Usage is computed by walking each
// user's scoped filesystem and cached briefly to avoid re-walking on every
// request in a burst of uploads.
package quota

import (
	"errors"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/spf13/afero"
	"golang.org/x/sync/singleflight"
)

// cacheTTL bounds how stale a usage figure can be before Usage recomputes it.
// Short enough that a quota nearing its limit is re-checked against fresh
// data within seconds; long enough that a burst of small uploads doesn't
// each trigger a full tree walk.
const cacheTTL = 15 * time.Second

// ErrQuotaExceeded is returned by CheckBeforeWrite when accepting the given
// number of incoming bytes would push the user over their configured quota.
var ErrQuotaExceeded = errors.New("quota exceeded")

// ExceededError is the ErrQuotaExceeded CheckBeforeWrite returns, with the
// numbers a person needs to act on it: how big the write was, how much is
// still free, and the quota itself (bytes). errors.Is(err,
// ErrQuotaExceeded) still holds.
type ExceededError struct {
	Needed    uint64
	Available uint64
	Quota     uint64
	// Reason is ReasonVersion when the space was needed to keep the
	// replaced content as an old version; "" for a plain write.
	Reason string
}

// ReasonVersion marks an ExceededError caused by keeping the previous
// version of an overwritten file (see MarkVersion).
const ReasonVersion = "version"

// MarkVersion tags err, when it is an *ExceededError, as caused by keeping
// the previous version, so the message can say so. Returns err.
func MarkVersion(err error) error {
	var exceeded *ExceededError
	if errors.As(err, &exceeded) {
		exceeded.Reason = ReasonVersion
	}
	return err
}

func (e *ExceededError) Error() string { return ErrQuotaExceeded.Error() }

// Is makes errors.Is(err, ErrQuotaExceeded) true for an *ExceededError.
func (e *ExceededError) Is(target error) bool { return target == ErrQuotaExceeded }

type cachedUsage struct {
	bytes      uint64
	computedAt time.Time
}

// ExcludeVersionsFor, when set, says whether userID's old versions of synced
// files (the ".stversions" directories inside their folders) stay out of
// their usage — an admin choice in the retention policy. A hook rather than
// an import, so this package stays independent of sync and users.
var ExcludeVersionsFor func(userID uint) bool

// versionsDirName is where synced folders keep old versions (Syncthing's
// own convention, also used by the sync package).
const versionsDirName = ".stversions"

var (
	mu    sync.Mutex
	byKey = make(map[uint]cachedUsage)

	// usageFlight collapses concurrent walks for the same user into one.
	usageFlight singleflight.Group

	// reserved tracks bytes CheckBeforeWrite has approved for userID but
	// that haven't landed on disk (and so aren't reflected in byKey's
	// cached usage) yet — see CheckBeforeWrite for why this exists.
	reserved = make(map[uint]uint64)
)

// Usage returns how many bytes the user identified by userID currently
// occupies within fs (which callers pass as the user's own scoped
// filesystem, e.g. users.User.Fs), using a short-lived cache.
func Usage(userID uint, fs afero.Fs) (uint64, error) {
	return UsageWithin(userID, fs, cacheTTL)
}

// UsageWithin is Usage with the caller saying how stale an answer it can
// live with. Computing a figure means walking the user's whole tree, so a
// background sweep that runs on a timer must not ask for a fresh one every
// pass: with maxAge below its own interval it re-walks every disk, of every
// user with a quota, forever (see sync.CheckQuotas). Decisions that must be
// exact — a write about to be accepted — use Usage.
func UsageWithin(userID uint, fs afero.Fs, maxAge time.Duration) (uint64, error) {
	mu.Lock()
	if c, ok := byKey[userID]; ok && time.Since(c.computedAt) < maxAge {
		mu.Unlock()
		return c.bytes, nil
	}
	mu.Unlock()

	// One walk per user at a time: uploads arrive in bursts, and without
	// this every request in a burst missed the cache together and each
	// ran its own full tree walk of the same disk. The others wait for
	// the first one's answer and share it.
	v, err, _ := usageFlight.Do(strconv.FormatUint(uint64(userID), 10), func() (interface{}, error) {
		var total int64
		var err error
		if ExcludeVersionsFor != nil && ExcludeVersionsFor(userID) {
			total, err = pathSizeExcept(fs, "/", versionsDirName)
		} else {
			total, err = PathSize(fs, "/")
		}
		if err != nil {
			return uint64(0), err
		}
		mu.Lock()
		byKey[userID] = cachedUsage{bytes: uint64(total), computedAt: time.Now()}
		mu.Unlock()
		return uint64(total), nil
	})
	if err != nil {
		return 0, err
	}
	return v.(uint64), nil
}

// IsUploadTemp recognises the hidden file of an upload still in progress
// (uploadTempPath in the http package). Its size is already counted: the
// upload reserved all of it.
func IsUploadTemp(name string) bool {
	return strings.HasPrefix(name, ".syncthing.") && strings.HasSuffix(name, ".fbupload.tmp")
}

// PathSize sums the size of every regular file at or under path within fs,
// except uploads in progress. It is exported so callers that need the size of
// a specific subtree before an operation (e.g. a copy) can check it without
// waiting for Usage's cache.
func PathSize(fs afero.Fs, path string) (int64, error) {
	return pathSizeExcept(fs, path, "")
}

// pathSizeExcept is PathSize skipping every directory named skipDir.
func pathSizeExcept(fs afero.Fs, path, skipDir string) (int64, error) {
	var total int64
	err := afero.Walk(fs, path, func(p string, info os.FileInfo, err error) error {
		if err != nil {
			// Gone since its folder was listed: it takes no space.
			if p != path && errors.Is(err, os.ErrNotExist) {
				return nil
			}
			return err
		}
		if info.IsDir() {
			if skipDir != "" && info.Name() == skipDir {
				return filepath.SkipDir
			}
			return nil
		}
		if !IsUploadTemp(info.Name()) {
			total += info.Size()
		}
		return nil
	})
	if err != nil {
		return 0, err
	}
	return total, nil
}

// Invalidate forces the next Usage call for userID to recompute instead of
// returning a cached figure. Call it right after accepting a write/delete
// that changes usage, so the very next quota check for that user is not
// working off stale data.
func Invalidate(userID uint) {
	mu.Lock()
	delete(byKey, userID)
	mu.Unlock()
}

// CheckBeforeWrite reports whether userID (whose configured limit is
// quotaBytes, with 0 meaning unlimited) has room for incomingBytes more data
// within fs. incomingBytes <= 0 is always allowed (nothing to account for).
//
// On success it also reserves incomingBytes against userID's quota until the
// returned release func is called — without that, N concurrent uploads each
// individually under the limit could all pass this check against the same
// cached usage figure and together push the user well over quota before any
// of their bytes are reflected in a recomputed Usage. Callers MUST call
// release exactly once after the write finishes, success or failure —
// typically `defer release()` right after a successful call, so every exit
// path releases it:
//
//	release, err := quota.CheckBeforeWrite(userID, fs, quotaBytes, size)
//	if err != nil { return err }
//	defer release()
//
// If the write outlives this call (spans multiple requests, e.g. a TUS
// resumable upload — see http/tus_handlers.go), the returned closure is
// useless past this request's lifetime; call ReleaseReservation(userID,
// incomingBytes) directly instead, wherever the write actually finishes or
// is abandoned.
//
// release is a no-op (nil-safe to call) when incomingBytes/quotaBytes made
// the check a no-op in the first place.
func CheckBeforeWrite(userID uint, fs afero.Fs, quotaBytes uint64, incomingBytes int64) (release func(), err error) {
	noop := func() {}
	if quotaBytes == 0 || incomingBytes <= 0 {
		return noop, nil
	}

	used, err := Usage(userID, fs)
	if err != nil {
		return noop, err
	}

	mu.Lock()
	defer mu.Unlock()

	if used+reserved[userID]+uint64(incomingBytes) > quotaBytes {
		var available uint64
		if taken := used + reserved[userID]; taken < quotaBytes {
			available = quotaBytes - taken
		}
		return noop, &ExceededError{Needed: uint64(incomingBytes), Available: available, Quota: quotaBytes}
	}
	reserved[userID] += uint64(incomingBytes)

	var released bool
	return func() {
		if released {
			return
		}
		released = true
		ReleaseReservation(userID, incomingBytes)
	}, nil
}

// ReleaseReservation undoes incomingBytes' worth of reservation
// CheckBeforeWrite made for userID. It's a plain, data-only counterpart to
// the release closure CheckBeforeWrite returns — needed wherever the write
// a reservation guards doesn't finish in the same call/request that made
// it, so there's no closure left to call. The TUS resumable-upload flow
// (http/tus_handlers.go) is exactly this: CheckBeforeWrite runs once, when
// the upload session is created, but the bytes actually land (or the
// upload is abandoned and its reservation must still be freed) in a later,
// separate HTTP request. Call it at most once per matching
// CheckBeforeWrite call.
func ReleaseReservation(userID uint, bytes int64) {
	if bytes <= 0 {
		return
	}
	mu.Lock()
	defer mu.Unlock()
	b := uint64(bytes)
	if reserved[userID] <= b {
		delete(reserved, userID)
	} else {
		reserved[userID] -= b
	}
}
