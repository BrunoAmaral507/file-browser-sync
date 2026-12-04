package fbhttp

import "testing"

// The app used to derive the sync address from the host the user typed to
// reach the API, and that is wrong whenever something in front of the API
// speaks HTTP and nothing else: behind Cloudflare's proxy the API's name
// resolves to Cloudflare, which carries no sync traffic, so the device
// dialled a host that never answers — and with global discovery and the
// public relays off, the two sides never found each other. Silently: no
// error reaches the screen, sync just never connects. Found deploying to a
// real server behind Cloudflare, 2026-11-27.
func TestSyncDialAddress(t *testing.T) {
	for _, c := range []struct {
		name       string
		configured string
		port       int
		want       string
	}{
		{
			// Nothing configured: the app keeps pairing the API's own host
			// with the port, which is right on a LAN and behind a plain
			// reverse proxy on the same machine.
			name: "unset stays empty", configured: "", port: 22000, want: "",
		},
		{name: "blanks count as unset", configured: "   ", port: 22000, want: ""},
		{
			name: "a host takes our port", configured: "casa.exemplo.br",
			port: 22000, want: "tcp://casa.exemplo.br:22000",
		},
		{
			name: "an IPv4 takes our port", configured: "203.0.113.7",
			port: 22000, want: "tcp://203.0.113.7:22000",
		},
		{
			// Without the brackets the last group would read as the port
			// and Syncthing would reject the device outright.
			name: "an IPv6 is bracketed", configured: "2001:db8::1",
			port: 22000, want: "tcp://[2001:db8::1]:22000",
		},
		{
			// A port was given, so ours is not the one to use: the router
			// may forward a different number to us.
			name: "a given port wins", configured: "casa.exemplo.br:2200",
			port: 22000, want: "tcp://casa.exemplo.br:2200",
		},
		{
			name:       "a bracketed IPv6 with a port is left alone",
			configured: "[2001:db8::1]:2200", port: 22000,
			want: "tcp://[2001:db8::1]:2200",
		},
		{
			// QUIC, or anything else the person deploying knows about.
			name:       "a full address is used as given",
			configured: "quic://casa.exemplo.br:22000", port: 22000,
			want: "quic://casa.exemplo.br:22000",
		},
	} {
		t.Run(c.name, func(t *testing.T) {
			if got := syncDialAddress(c.configured, c.port); got != c.want {
				t.Errorf("syncDialAddress(%q, %d) = %q; want %q",
					c.configured, c.port, got, c.want)
			}
		})
	}
}
