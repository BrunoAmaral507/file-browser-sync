package retention

import "testing"

func TestEffective(t *testing.T) {
	if got := Effective(nil, nil); got != Default() {
		t.Fatalf("nothing configured: got %+v, want the default", got)
	}

	instance := &Policy{KeepPerFile: 3, MaxAgeDays: 30}
	if got := Effective(nil, instance); got.KeepPerFile != 3 || got.MaxAgeDays != 30 {
		t.Fatalf("instance default not used: %+v", got)
	}

	user := &Policy{KeepPerFile: 0, MaxTotalFiles: -4, CountsTowardQuota: false}
	got := Effective(user, instance)
	if got.KeepPerFile != DefaultKeepPerFile || got.MaxTotalFiles != 0 || got.MaxAgeDays != 0 {
		t.Fatalf("user override not normalized or not preferred: %+v", got)
	}
}

func TestQuotaPercent(t *testing.T) {
	p := Policy{MaxQuotaPercent: 150}.Normalized()
	if p.MaxQuotaPercent != 100 {
		t.Fatalf("over 100 not clamped: %d", p.MaxQuotaPercent)
	}
	if p := (Policy{MaxQuotaPercent: -3}).Normalized(); p.MaxQuotaPercent != 0 {
		t.Fatalf("negative not clamped: %d", p.MaxQuotaPercent)
	}
	half := Policy{MaxQuotaPercent: 50}
	if got := half.ForQuota(10 << 20).MaxTotalBytes; got != 5<<20 {
		t.Fatalf("50%% of 10 MiB = %d", got)
	}
	if got := half.ForQuota(0).MaxTotalBytes; got != 0 {
		t.Fatalf("no quota must not cap: %d", got)
	}
	tight := Policy{MaxQuotaPercent: 50, MaxTotalBytes: 1 << 20}
	if got := tight.ForQuota(10 << 20).MaxTotalBytes; got != 1<<20 {
		t.Fatalf("the smaller cap must win: %d", got)
	}
	if !half.HasTotalLimits() || (Policy{KeepPerFile: 5}).HasTotalLimits() {
		t.Fatal("HasTotalLimits")
	}
}
