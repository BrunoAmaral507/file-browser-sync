package fbhttp

import (
	"io"
	"log"
	"net"
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/gorilla/websocket"

	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

const (
	tunnelPingPeriod = 30 * time.Second
	tunnelPongWait   = 75 * time.Second
	tunnelBuffer     = 64 * 1024

	// A computer holds a few connections at most; this only keeps one account
	// from exhausting the server's sockets.
	tunnelsPerUser = 32
)

var tunnelUpgrader = websocket.Upgrader{
	ReadBufferSize:  tunnelBuffer,
	WriteBufferSize: tunnelBuffer,
}

var (
	tunnelMu    sync.Mutex
	tunnelCount = map[uint]int{}
)

// takeTunnel reserves one of the user's tunnels; release gives it back.
func takeTunnel(userID uint) (release func(), ok bool) {
	tunnelMu.Lock()
	defer tunnelMu.Unlock()
	if tunnelCount[userID] >= tunnelsPerUser {
		return nil, false
	}
	tunnelCount[userID]++
	return func() {
		tunnelMu.Lock()
		defer tunnelMu.Unlock()
		if tunnelCount[userID]--; tunnelCount[userID] <= 0 {
			delete(tunnelCount, userID)
		}
	}, true
}

// syncTunnelHandler carries a device's Syncthing connection over the same
// HTTPS as everything else (GET /api/sync/tunnel, WebSocket, binary frames =
// the raw byte stream). It dials this server's own Syncthing and nothing
// else: no address ever comes from the request. Syncthing's own TLS runs
// inside, so a device still has to be paired to get anywhere.
func syncTunnelHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		port := svc.SyncListenPort(r.Context())
		if port <= 0 {
			return http.StatusServiceUnavailable, nil
		}
		release, ok := takeTunnel(d.user.ID)
		if !ok {
			return http.StatusTooManyRequests, nil
		}
		defer release()
		target, err := net.DialTimeout("tcp", net.JoinHostPort("127.0.0.1", strconv.Itoa(port)), 10*time.Second)
		if err != nil {
			return http.StatusBadGateway, err
		}
		defer target.Close()
		ws, err := tunnelUpgrader.Upgrade(w, r, nil)
		if err != nil {
			return 0, nil // Upgrade already answered
		}
		defer ws.Close()
		log.Printf("sync tunnel: %s from %s", d.user.Username, clientIP(r, d.server))
		pipeTunnel(ws, target)
		return 0, nil
	})
}

// pipeTunnel copies both ways until either side ends.
func pipeTunnel(ws *websocket.Conn, target net.Conn) {
	_ = ws.SetReadDeadline(time.Now().Add(tunnelPongWait))
	ws.SetPongHandler(func(string) error {
		return ws.SetReadDeadline(time.Now().Add(tunnelPongWait))
	})

	done := make(chan struct{})
	go func() {
		defer close(done)
		defer target.Close()
		for {
			kind, frame, err := ws.NextReader()
			if err != nil || kind != websocket.BinaryMessage {
				return
			}
			_ = ws.SetReadDeadline(time.Now().Add(tunnelPongWait))
			if _, err := io.Copy(target, frame); err != nil {
				return
			}
		}
	}()
	go func() {
		tick := time.NewTicker(tunnelPingPeriod)
		defer tick.Stop()
		for {
			select {
			case <-done:
				return
			case <-tick.C:
				if ws.WriteControl(websocket.PingMessage, nil, time.Now().Add(WSWriteDeadline)) != nil {
					return
				}
			}
		}
	}()

	buf := make([]byte, tunnelBuffer)
	for {
		n, err := target.Read(buf)
		if n > 0 {
			_ = ws.SetWriteDeadline(time.Now().Add(tunnelPongWait))
			if ws.WriteMessage(websocket.BinaryMessage, buf[:n]) != nil {
				break
			}
		}
		if err != nil {
			break
		}
	}
	ws.Close()
	<-done
}
