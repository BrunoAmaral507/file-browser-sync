package sync

import (
	"crypto/rand"
	"encoding/base32"
	"encoding/hex"
	"strings"
)

// randomID returns an opaque, unguessable identifier suitable for a public
// SyncFolder/DeviceLink ID or an internal Syncthing folder ID — never a
// value derived from anything predictable.
func randomID() (string, error) {
	buf := make([]byte, 16)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return hex.EncodeToString(buf), nil
}

// crockfordBase32 is Douglas Crockford's Base32 alphabet
// (https://www.crockford.com/base32.html): the same 32 symbols as RFC 4648's
// standard alphabet, minus I/L/O/U, so a human reading a pairing code off
// one device's screen and typing it into another never has to guess whether
// a character was a letter or a visually similar digit. base32.StdEncoding
// (RFC 4648's real alphabet) does NOT have this property — it keeps all of
// A-Z, ambiguous characters included — despite an earlier version of this
// comment claiming otherwise.
var crockfordBase32 = base32.NewEncoding("0123456789ABCDEFGHJKMNPQRSTVWXYZ").WithPadding(base32.NoPadding)

// randomPairingCode returns a short, opaque, single-use pairing code —
// Crockford Base32 keeps it typeable/scannable without ambiguous
// characters, unlike raw hex or RFC 4648's standard Base32 alphabet.
func randomPairingCode() (string, error) {
	buf := make([]byte, 10)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return crockfordBase32.EncodeToString(buf), nil
}

// NormalizePairingCode turns what a person typed into the canonical code:
// upper case, with the grouping spaces/dashes the UI shows removed, and
// Crockford's own decoding substitutions (O→0, I/L→1) applied, so a code
// read off a screen as "1r3t 9xkq…" or "IR3T-9XKQ…" still matches.
func NormalizePairingCode(code string) string {
	var b strings.Builder
	for _, r := range strings.ToUpper(code) {
		switch r {
		case ' ', '-', '\t':
			continue
		case 'O':
			r = '0'
		case 'I', 'L':
			r = '1'
		}
		b.WriteRune(r)
	}
	return b.String()
}
