// Package retention describes how long old versions of synced files (and
// the deleted files kept among them — the "Lixeira") are retained.
//
// It lives on its own, depending on nothing, because three packages that
// must not import each other need the same type: settings (the instance-wide
// default an admin sets), users (a per-user override) and sync (which
// enforces it). The quota package only learns, through a hook, whether a
// user's versions count toward their quota.
package retention

import "math"

// DefaultKeepPerFile is how many old versions of one file are kept when
// nothing else is configured — the product's behavior before these limits
// existed.
const DefaultKeepPerFile = 5

// Policy bounds the old versions a user's synced folders keep. Every limit
// is applied oldest-first; zero means "no limit", except KeepPerFile, which
// is always at least 1 (a versioner keeping nothing is no versioner).
type Policy struct {
	// KeepPerFile is how many old versions of each file are kept.
	KeepPerFile int `json:"keepPerFile"`
	// MaxAgeDays removes versions older than this many days.
	MaxAgeDays int `json:"maxAgeDays"`
	// MaxTotalBytes caps the combined size of all of the user's versions.
	MaxTotalBytes uint64 `json:"maxTotalBytes"`
	// MaxTotalFiles caps how many versions the user keeps across all files.
	MaxTotalFiles int `json:"maxTotalFiles"`
	// MaxQuotaPercent caps versions + Lixeira at this percentage of the
	// user's quota (0 = no cap; users without a quota are not affected).
	// A share of the quota, not of the space left: what was deleted
	// yesterday must not vanish because the user uploaded something today.
	// Mostly useful when CountsTowardQuota is off — one number that scales
	// with each user instead of a byte cap set user by user.
	MaxQuotaPercent int `json:"maxQuotaPercent"`
	// CountsTowardQuota decides whether versions use the user's quota.
	CountsTowardQuota bool `json:"countsTowardQuota"`
}

// Default is the policy of an instance nobody configured: five versions per
// file, no other limit, counted in the quota — exactly how versioning worked
// before this package existed.
func Default() Policy {
	return Policy{KeepPerFile: DefaultKeepPerFile, CountsTowardQuota: true}
}

// Normalized returns p with out-of-range values brought back into range.
func (p Policy) Normalized() Policy {
	if p.KeepPerFile <= 0 {
		p.KeepPerFile = DefaultKeepPerFile
	}
	if p.MaxAgeDays < 0 {
		p.MaxAgeDays = 0
	}
	if p.MaxTotalFiles < 0 {
		p.MaxTotalFiles = 0
	}
	if p.MaxQuotaPercent < 0 {
		p.MaxQuotaPercent = 0
	}
	if p.MaxQuotaPercent > 100 {
		p.MaxQuotaPercent = 100
	}
	return p
}

// HasTotalLimits reports whether anything besides KeepPerFile can remove
// versions — whether an archive must be followed by a prune.
func (p Policy) HasTotalLimits() bool {
	return p.MaxAgeDays > 0 || p.MaxTotalFiles > 0 || p.MaxTotalBytes > 0 || p.MaxQuotaPercent > 0
}

// ForQuota folds MaxQuotaPercent into MaxTotalBytes for a user with
// quotaBytes (0 = no quota): the smaller of the two caps wins.
func (p Policy) ForQuota(quotaBytes uint64) Policy {
	if p.MaxQuotaPercent <= 0 || quotaBytes == 0 {
		return p
	}
	// Multiply first (dividing first lost bytes: 50% of 10 MiB came out
	// 26 bytes short); only a quota near 2^64 would overflow that.
	var limit uint64
	if quotaBytes <= math.MaxUint64/100 {
		limit = quotaBytes * uint64(p.MaxQuotaPercent) / 100
	} else {
		limit = quotaBytes / 100 * uint64(p.MaxQuotaPercent)
	}
	if p.MaxTotalBytes == 0 || limit < p.MaxTotalBytes {
		p.MaxTotalBytes = limit
	}
	return p
}

// Effective picks the policy that applies to a user: their own override when
// an admin set one, else the instance default, else Default.
func Effective(user, instance *Policy) Policy {
	switch {
	case user != nil:
		return user.Normalized()
	case instance != nil:
		return instance.Normalized()
	default:
		return Default()
	}
}
