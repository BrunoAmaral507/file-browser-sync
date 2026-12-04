package syncthingmgr

import (
	"context"
	"net"
	"net/http"
)

// dialTransport returns an http.RoundTripper wired to dial network/address (a
// unix socket path, or a host:port) instead of resolving a real host, plus
// the dummy base URL to use with it. Syncthing's REST API only ever needs to
// be reached over this local channel — see docs/decisoes/fork-e-sync.md for
// why it is never exposed beyond it.
func dialTransport(network, address string) (http.RoundTripper, string) {
	dialer := &net.Dialer{}
	transport := &http.Transport{
		DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			return dialer.DialContext(ctx, network, address)
		},
	}

	baseURL := "http://syncthing.local"
	if network != "unix" {
		baseURL = "http://" + address
	}

	return transport, baseURL
}

// apiKeyTransport injects the engine's current API key into every request.
// A function, not a stored string, because the key is generated inside
// Start() — after the http.Client this wraps is already built in New().
type apiKeyTransport struct {
	base   http.RoundTripper
	apiKey func() string
}

func (t *apiKeyTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	req = req.Clone(req.Context())
	if key := t.apiKey(); key != "" {
		req.Header.Set("X-API-Key", key)
	}
	return t.base.RoundTrip(req)
}

// Client returns an HTTP client that authenticates itself to the local
// Syncthing sidecar automatically, and its base URL — for packages (the sync
// domain) that need to call Syncthing REST endpoints this package does not
// wrap itself. Callers never see the API key, so it cannot leak through a
// caller logging a request. Never share this beyond server-side code that
// already trusts the engine.
func (e *Engine) Client() (*http.Client, string) {
	return e.httpClient, e.baseURL
}
