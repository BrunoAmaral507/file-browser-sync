package fbhttp

import (
	"bytes"
	"crypto/rand"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"github.com/brunoamaral507/file-browser-sync/server/settings"
)

// tunnelPair is a WebSocket client and the TCP end its bytes come out of.
func tunnelPair(t *testing.T) (*websocket.Conn, net.Conn) {
	t.Helper()
	near, far := net.Pipe()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ws, err := tunnelUpgrader.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		pipeTunnel(ws, near)
	}))
	t.Cleanup(srv.Close)
	ws, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(srv.URL, "http"), nil)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { ws.Close(); far.Close() })
	return ws, far
}

func TestTunnelCarriesBytesBothWays(t *testing.T) {
	ws, far := tunnelPair(t)
	sent := make([]byte, 1<<20)
	_, _ = rand.Read(sent)

	go func() { _ = ws.WriteMessage(websocket.BinaryMessage, sent) }()
	got := make([]byte, len(sent))
	if _, err := io.ReadFull(far, got); err != nil || !bytes.Equal(got, sent) {
		t.Fatalf("device to server: %v, equal=%v", err, bytes.Equal(got, sent))
	}

	go func() { _, _ = far.Write(sent) }()
	var back []byte
	for len(back) < len(sent) {
		_, frame, err := ws.ReadMessage()
		if err != nil {
			t.Fatal(err)
		}
		back = append(back, frame...)
	}
	if !bytes.Equal(back, sent) {
		t.Fatal("server to device: bytes differ")
	}
}

func TestTunnelEndsWhenEitherSideDoes(t *testing.T) {
	ws, far := tunnelPair(t)
	ws.Close()
	_ = far.SetReadDeadline(time.Now().Add(5 * time.Second))
	if _, err := far.Read(make([]byte, 1)); err != io.EOF {
		t.Fatalf("Syncthing side after the device left: %v; want EOF", err)
	}

	ws, far = tunnelPair(t)
	far.Close()
	_ = ws.SetReadDeadline(time.Now().Add(5 * time.Second))
	_, _, err := ws.ReadMessage()
	if err == nil {
		t.Fatal("device still connected after Syncthing left")
	}
	if ne, ok := err.(net.Error); ok && ne.Timeout() {
		t.Fatal("device was left hanging after Syncthing left")
	}
}

// Text is not part of the protocol: it ends the tunnel instead of reaching
// Syncthing as bytes.
func TestTunnelRefusesText(t *testing.T) {
	ws, far := tunnelPair(t)
	_ = ws.WriteMessage(websocket.TextMessage, []byte("oi"))
	_ = far.SetReadDeadline(time.Now().Add(5 * time.Second))
	if n, err := far.Read(make([]byte, 8)); err != io.EOF {
		t.Fatalf("read %d bytes, %v; want EOF", n, err)
	}
}

func TestTunnelNeedsLogin(t *testing.T) {
	st := quotaUserStorage(t, t.TempDir(), 0, []byte("test-signing-key"))
	rec := httptest.NewRecorder()
	req, _ := http.NewRequest(http.MethodGet, "/", http.NoBody)
	handle(syncTunnelHandler(nil), "", st, &settings.Server{}).ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("status %d; want 401", rec.Code)
	}
}

func TestTunnelsPerUserAreLimited(t *testing.T) {
	const user, other = 9001, 9002
	var releases []func()
	for i := 0; i < tunnelsPerUser; i++ {
		release, ok := takeTunnel(user)
		if !ok {
			t.Fatalf("tunnel %d refused", i)
		}
		releases = append(releases, release)
	}
	if _, ok := takeTunnel(user); ok {
		t.Fatal("went over the limit")
	}
	if release, ok := takeTunnel(other); !ok {
		t.Fatal("one account's limit reached another's")
	} else {
		release()
	}
	for _, release := range releases {
		release()
	}
	if len(tunnelCount) != 0 {
		t.Fatalf("count left behind: %v", tunnelCount)
	}
}
