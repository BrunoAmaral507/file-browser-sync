package fbhttp

import "testing"

// The served page says which language it is in before Vue can: that HTML is
// painted empty, so a browser has nothing to go by but the attribute. It was
// hardcoded to "en", and Chrome on a phone offered to translate a Portuguese
// page — accepting it rewrote the user's own folder names on screen
// ("Musicas" came back as "Músicos"). Found reviewing the web app on a
// phone, 2026-11-12.
func TestIndexLocaleFollowsTheInstanceDefault(t *testing.T) {
	if got := indexLocale("pt-br"); got != "pt-br" {
		t.Errorf("indexLocale(\"pt-br\") = %q; want pt-br", got)
	}
	if got := indexLocale("de"); got != "de" {
		t.Errorf("indexLocale(\"de\") = %q; want de", got)
	}
	// No default was ever set: the old literal, rather than an empty
	// attribute that no browser can read.
	if got := indexLocale(""); got != "en" {
		t.Errorf("indexLocale(\"\") = %q; want en", got)
	}
}
