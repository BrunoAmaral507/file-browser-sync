package sync

import "testing"

func TestNormalizePairingCodeAcceptsHumanTypedVariants(t *testing.T) {
	const canonical = "1R3T9XKQ0ABCDEFG"
	for _, typed := range []string{
		"1R3T9XKQ0ABCDEFG",
		"1r3t 9xkq 0abc defg",
		"IR3T-9XKQ-OABC-DEFG",
		"lr3t9xkqoabcdefg",
	} {
		if got := NormalizePairingCode(typed); got != canonical {
			t.Errorf("NormalizePairingCode(%q) = %q, want %q", typed, got, canonical)
		}
	}
}
