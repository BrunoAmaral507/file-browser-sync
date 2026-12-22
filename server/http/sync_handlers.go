package fbhttp

import (
	"encoding/json"
	"errors"
	"io/fs"
	"net"
	"net/http"
	"net/url"
	"path"
	"strconv"
	"strings"
	"time"

	"github.com/gorilla/mux"
	"github.com/gorilla/websocket"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/sharing"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

const (
	// syncEventsPongWait bounds how long the /api/sync/events connection can
	// stay silent before it's considered dead — reset on every pong.
	syncEventsPongWait = 60 * time.Second
	// syncEventsPingPeriod must stay comfortably under syncEventsPongWait so
	// a ping reaches the client (and its pong comes back) before the read
	// deadline it renews would otherwise expire.
	syncEventsPingPeriod = 45 * time.Second
	// syncEventsOwnedRefresh: how often an event for an unknown folder may
	// re-read the user's folders (a new one's events reach the web at once).
	syncEventsOwnedRefresh = 2 * time.Second
)

// syncNotConfigured is returned by every /api/sync handler when the server
// was started without a Syncthing sidecar (no --syncthingBinary) — the
// domain exists in the API but has nothing to orchestrate.
func syncNotConfigured() (int, error) {
	return http.StatusServiceUnavailable, errors.New("sync: no está configurado neste servidor")
}

func syncErrToStatus(err error) int {
	switch {
	case errors.Is(err, fberrors.ErrNotExist):
		return http.StatusNotFound
	case errors.Is(err, fberrors.ErrPermissionDenied):
		return http.StatusForbidden
	case errors.Is(err, fbsync.ErrPathEscapesScope):
		return http.StatusBadRequest
	case errors.Is(err, fbsync.ErrFolderOverlap):
		return http.StatusConflict
	case errors.Is(err, fbsync.ErrFormerPath):
		return http.StatusServiceUnavailable
	case errors.Is(err, fbsync.ErrArchiveFailed), errors.Is(err, quota.ErrQuotaExceeded):
		return http.StatusInsufficientStorage
	default:
		return http.StatusInternalServerError
	}
}

// redactFolder blanks what only the server needs to know of a folder's moves.
// SyncFolder.STFolderID stays: the desktop/mobile client legitimately needs it: to actually
// sync a folder, its own local Syncthing engine must register a folder
// using that exact same ID (Syncthing matches folders across devices by ID,
// not by label/path) — see apps/packages/lv_sync_engine. Unlike a paired
// device's real Syncthing ID (still redacted below), knowing your own
// folder's ID grants no capability beyond what the owning, authenticated
// user already has through this same API.
func redactFolder(f *fbsync.SyncFolder) *fbsync.SyncFolder {
	f.FormerPaths, f.MovingFrom, f.MovingTo = nil, "", ""
	return f
}

func redactFolders(fs []*fbsync.SyncFolder) []*fbsync.SyncFolder {
	for _, f := range fs {
		redactFolder(f)
	}
	return fs
}

// folderReader is whose folder id is, for reading it (status, tree,
// errors, conflicts, versions): the user's own, or a folder someone shared
// with them (server/sharing) — then its owner. Changing a folder
// (pause, settings, ignores, delete, resolving, restoring) stays the
// owner's: those handlers keep d.user.ID.
func folderReader(svc *fbsync.Service, d *data, id string) uint {
	if _, err := svc.GetFolder(d.user.ID, id); err == nil {
		return d.user.ID
	}
	if a, err := sharingMgr.AccessTo(d.user.ID, id); err == nil {
		return a.Folder.OwnerUserID
	}
	return d.user.ID
}

// folderResponse is a folder in the list — for a folder someone shared
// with me, with how and by whom, and its name in place of the owner's
// path.
type folderResponse struct {
	*fbsync.SyncFolder
	Path string `json:"path"`
	// "read" / "write" for a shared folder; empty for my own.
	Access    string `json:"access,omitempty"`
	OwnerName string `json:"ownerName,omitempty"`
	// The share it came through (/api/shared/{grantId}/… reaches its files).
	GrantID uint `json:"grantId,omitempty"`
}

// redactDevice blanks a paired device's internal Syncthing ID before a
// DeviceLink ever reaches renderJSON — the model's json tags can't do this
// themselves (see sync/models.go), so every response path through this file
// must call this explicitly, the same way usersGetHandler blanks
// User.Password before rendering it. No client-side flow needs a peer
// device's Syncthing ID (only the pairing exchange does, server-to-server).
func redactDevice(d *fbsync.DeviceLink) *fbsync.DeviceLink {
	d.STDeviceID = ""
	return d
}

type createFolderBody struct {
	Label          string      `json:"label"`
	Path           string      `json:"path"`
	Mode           fbsync.Mode `json:"mode"`
	VersionsToKeep int         `json:"versionsToKeep"`
	MaxConflicts   int         `json:"maxConflicts"`
	IgnoreDelete   bool        `json:"ignoreDelete"`
}

func syncFoldersHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}

		switch r.Method {
		case http.MethodGet:
			folders, err := svc.ListFolders(d.user.ID)
			if err != nil {
				return syncErrToStatus(err), err
			}
			// Apps ask for the folders shared with them too; the web's
			// sync pages list only the user's own.
			if r.URL.Query().Get("include") != "shared" {
				return renderJSON(w, r, redactFolders(folders))
			}
			res := make([]folderResponse, 0, len(folders))
			for _, f := range folders {
				res = append(res, folderResponse{SyncFolder: redactFolder(f), Path: f.PathRelative})
			}
			shared, err := sharingMgr.SharedFolders(d.user.ID)
			if err != nil {
				return http.StatusInternalServerError, err
			}
			mounts := mountsFor(d)
			for i := range shared {
				res = append(res, sharedFolderResponse(d, &shared[i], mounts))
			}
			return renderJSON(w, r, res)

		case http.MethodPost:
			var body createFolderBody
			if r.Body == nil {
				return http.StatusBadRequest, fberrors.ErrEmptyRequest
			}
			if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
				return http.StatusBadRequest, err
			}
			if body.Path == "" {
				return http.StatusBadRequest, errors.New("path is required")
			}
			if body.Mode == "" {
				body.Mode = fbsync.ModeBidirectional
			}

			// In a folder someone shared with me (a mount in my files): it
			// becomes its owner's synced folder, shared with my devices —
			// "Sincronizar pasta" works the same on it as on my own.
			if m, rest := findMount(d, body.Path); m != nil && sharingMgr != nil {
				if !m.Grant.IsDir {
					return http.StatusBadRequest, sharing.ErrNotAFolder
				}
				if status, err := mayStartSync(d, m.Grant.ID, rest); status != 0 {
					return status, err
				}
				a, err := sharingMgr.StartSync(r.Context(), d.user.ID, m.Grant.ID, rest)
				if errors.Is(err, sharing.ErrNested) {
					return http.StatusConflict, err
				} else if err != nil {
					return syncErrToStatus(err), err
				}
				return renderJSON(w, r, sharedFolderResponse(d, a, mountsFor(d)))
			}

			if formerMount(d, body.Path) {
				return http.StatusServiceUnavailable, fbsync.ErrFormerPath
			}

			if !body.Mode.AllowedFor(d.user.Perm) || !d.CheckRules(body.Path) {
				return http.StatusForbidden, nil
			}
			if err := checkDescendants(d, slashClean(body.Path), ""); err != nil && !errors.Is(err, fs.ErrNotExist) {
				return errToStatus(err), err
			}
			folder, err := svc.CreateFolder(r.Context(), d.user.ID, body.Label, body.Path, body.Mode, body.VersionsToKeep, body.MaxConflicts, body.IgnoreDelete)
			if err != nil {
				return syncErrToStatus(err), err
			}
			// Already shared with people? Their devices get it too.
			sharingMgr.Kick()
			return renderJSON(w, r, redactFolder(folder))

		default:
			return http.StatusMethodNotAllowed, nil
		}
	})
}

func syncFolderHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		switch r.Method {
		case http.MethodGet:
			folder, err := svc.GetFolder(folderReader(svc, d, id), id)
			if err != nil {
				return syncErrToStatus(err), err
			}
			return renderJSON(w, r, redactFolder(folder))

		case http.MethodDelete:
			deleteFiles := r.URL.Query().Get("apagarArquivos") == "true"
			if deleteFiles {
				folder, err := svc.GetFolder(d.user.ID, id)
				if err != nil {
					return syncErrToStatus(err), err
				}
				// The same answer DELETE /api/resources gives.
				p := slashClean(folder.PathRelative)
				if p == "/" || !d.user.Perm.Delete || !d.CheckRules(p) {
					return http.StatusForbidden, nil
				}
				if err := checkDescendants(d, p, ""); err != nil && !errors.Is(err, fs.ErrNotExist) {
					return errToStatus(err), err
				}
				defer quota.Invalidate(d.user.ID)
			}
			if err := svc.DeleteFolder(r.Context(), d.user.ID, id, deleteFiles); err != nil {
				return syncErrToStatus(err), err
			}
			return http.StatusNoContent, nil

		default:
			return http.StatusMethodNotAllowed, nil
		}
	})
}

func syncFolderPauseHandler(svc *fbsync.Service, paused bool) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]
		folder, err := svc.SetFolderPaused(r.Context(), d.user.ID, id, paused)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, redactFolder(folder))
	})
}

func syncFolderStatusHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		// Still a superset of the original {"state": …} response, so older
		// clients reading only "state" keep working.
		info, err := svc.FolderStatusInfo(r.Context(), folderReader(svc, d, id), id)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, info)
	})
}

func syncFolderErrorsHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		errs, err := svc.FolderErrors(r.Context(), folderReader(svc, d, id), id)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, errs)
	})
}

func syncFolderTreeHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		tree, err := svc.FolderTree(r.Context(), folderReader(svc, d, id), id)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, tree)
	})
}

// syncFolderIgnoredHandler lists the names directly inside ?dir= (folder
// relative) that the folder's ignore rules keep out of sync — the file
// listing marks those rows "Não sincroniza".
func syncFolderIgnoredHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]
		names, err := svc.IgnoredIn(r.Context(), folderReader(svc, d, id), id, r.URL.Query().Get("dir"))
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, map[string][]string{"ignored": names})
	})
}

type folderSettingsBody struct {
	VersionsToKeep int  `json:"versionsToKeep"`
	MaxConflicts   int  `json:"maxConflicts"`
	IgnoreDelete   bool `json:"ignoreDelete"`
}

func syncFolderSettingsHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		if r.Body == nil {
			return http.StatusBadRequest, fberrors.ErrEmptyRequest
		}
		var body folderSettingsBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			return http.StatusBadRequest, err
		}

		folder, err := svc.SetFolderSettings(r.Context(), d.user.ID, id, body.VersionsToKeep, body.MaxConflicts, body.IgnoreDelete)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, redactFolder(folder))
	})
}

type ignorePatternsBody struct {
	Patterns []string `json:"patterns"`
}

func syncFolderIgnoresHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		switch r.Method {
		case http.MethodGet:
			patterns, err := svc.ListIgnorePatterns(r.Context(), folderReader(svc, d, id), id)
			if err != nil {
				return syncErrToStatus(err), err
			}
			return renderJSON(w, r, ignorePatternsBody{Patterns: patterns})

		case http.MethodPut:
			if r.Body == nil {
				return http.StatusBadRequest, fberrors.ErrEmptyRequest
			}
			var body ignorePatternsBody
			if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
				return http.StatusBadRequest, err
			}
			if err := svc.SetIgnorePatterns(r.Context(), d.user.ID, id, body.Patterns); err != nil {
				return syncErrToStatus(err), err
			}
			return renderJSON(w, r, body)

		default:
			return http.StatusMethodNotAllowed, nil
		}
	})
}

func syncDevicesHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}

		switch r.Method {
		case http.MethodGet:
			devices, err := svc.ListDeviceStatuses(r.Context(), d.user.ID)
			if err != nil {
				return syncErrToStatus(err), err
			}
			for _, dev := range devices {
				redactDevice(dev.DeviceLink)
			}
			return renderJSON(w, r, devices)

		default:
			return http.StatusMethodNotAllowed, nil
		}
	})
}

func syncFolderConflictsHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]
		conflicts, err := svc.ListConflicts(folderReader(svc, d, id), id)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, conflicts)
	})
}

type resolveConflictBody struct {
	Path   string                `json:"path"`
	Action fbsync.ConflictAction `json:"action"`
}

func syncFolderConflictResolveHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		if r.Body == nil {
			return http.StatusBadRequest, fberrors.ErrEmptyRequest
		}
		var body resolveConflictBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			return http.StatusBadRequest, err
		}
		if body.Path == "" {
			return http.StatusBadRequest, errors.New("path is required")
		}

		if err := svc.ResolveConflict(d.user.ID, id, body.Path, body.Action); err != nil {
			return syncErrToStatus(err), err
		}
		return http.StatusNoContent, nil
	})
}

func syncFolderVersionsHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		versions, err := svc.ListVersions(r.Context(), folderReader(svc, d, id), id)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, versions)
	})
}

type restoreVersionBody struct {
	Path        string    `json:"path"`
	VersionTime time.Time `json:"versionTime"`
}

// syncFolderVersionFileHandler sends one kept version as a download
// (?path=…&versionTime=RFC3339) — always an attachment, never inline: an old
// .html/.svg opened from this origin would run as the app.
func syncFolderVersionFileHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		if !d.user.Perm.Download {
			return http.StatusForbidden, nil
		}
		q := r.URL.Query()
		versionTime, err := time.Parse(time.RFC3339Nano, q.Get("versionTime"))
		if q.Get("path") == "" || err != nil {
			return http.StatusBadRequest, errors.New("path and versionTime are required")
		}
		f, info, err := svc.OpenVersion(d.user.ID, mux.Vars(r)["id"], q.Get("path"), versionTime)
		if err != nil {
			return syncErrToStatus(err), err
		}
		defer f.Close()

		name := path.Base(q.Get("path"))
		w.Header().Set("Content-Disposition", "attachment; filename*=utf-8''"+url.PathEscape(name))
		w.Header().Set("Cache-Control", "private")
		http.ServeContent(w, r, name, info.ModTime(), f)
		return 0, nil
	})
}

func syncFolderVersionRestoreHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]

		if r.Body == nil {
			return http.StatusBadRequest, fberrors.ErrEmptyRequest
		}
		var body restoreVersionBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			return http.StatusBadRequest, err
		}
		if body.Path == "" || body.VersionTime.IsZero() {
			return http.StatusBadRequest, errors.New("path and versionTime are required")
		}

		if err := svc.RestoreVersion(r.Context(), d.user.ID, id, body.Path, body.VersionTime); err != nil {
			return syncErrToStatus(err), err
		}
		return http.StatusNoContent, nil
	})
}

// syncOwnedFolderSet returns the Syncthing folder IDs the given user
// currently owns, used by syncEventsHandler to decide which events from the
// broker's global feed may be forwarded to that user's connection — each
// with its path on the server, cut from the error texts forwarded
// (fbsync.PublicEvent).
func syncOwnedFolderSet(svc *fbsync.Service, userID uint) (map[string]string, error) {
	roots, err := svc.FolderRoots(userID)
	if err != nil {
		return nil, err
	}
	// Folders shared with the user: their events too, cleaned the same way.
	shared, err := sharingMgr.SharedFolders(userID)
	if err != nil {
		return roots, nil
	}
	for _, a := range shared {
		roots[a.Folder.STFolderID] = svc.FolderRoot(a.Folder)
	}
	return roots, nil
}

// syncEventsHandler upgrades to a WebSocket and streams the Syncthing
// sidecar's own event feed to the logged-in user, translated to only the
// events for folders that user owns — the shared broker's feed is global
// (every folder on the server), and nothing here may leak another owner's
// folder activity (single-tenant multi-user invariant, same as every other
// /api/sync handler).
func syncEventsHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}

		owned, err := syncOwnedFolderSet(svc, d.user.ID)
		if err != nil {
			return syncErrToStatus(err), err
		}
		ownedAt := time.Now()

		conn, err := upgrader.Upgrade(w, r, nil)
		if err != nil {
			return http.StatusInternalServerError, err
		}
		defer conn.Close()

		events, unsubscribe := svc.Events().Subscribe()
		defer unsubscribe()

		// Without a read deadline, a client whose connection dies without a
		// clean TCP close (laptop sleep, NAT/wifi drop — no FIN/RST) leaves
		// conn.ReadMessage() below blocked forever, leaking this goroutine
		// and its EventBroker subscriber channel for the life of the
		// process. The deadline is renewed on every pong, and a ping is sent
		// periodically below to elicit one from a client that's still alive.
		_ = conn.SetReadDeadline(time.Now().Add(syncEventsPongWait))
		conn.SetPongHandler(func(string) error {
			return conn.SetReadDeadline(time.Now().Add(syncEventsPongWait))
		})

		// Reading (and discarding) incoming messages is only here to detect
		// the client closing the connection (or going silent past the read
		// deadline above) — this handler never expects the client to send
		// anything itself.
		closed := make(chan struct{})
		go func() {
			defer close(closed)
			for {
				if _, _, err := conn.ReadMessage(); err != nil {
					return
				}
			}
		}()

		pingTicker := time.NewTicker(syncEventsPingPeriod)
		defer pingTicker.Stop()

		for {
			select {
			case ev, ok := <-events:
				if !ok {
					return 0, nil
				}
				// Events with no folder scope (e.g. device connected/
				// disconnected) can carry a peer's real Syncthing device ID
				// in their payload — this project never exposes that (see
				// redactDevice) — so only folder-scoped events for a folder
				// this user owns are ever forwarded.
				folderID, has := ev.FolderID()
				root, mine := owned[folderID]
				// A folder this connection doesn't know yet may be one just
				// created (the app adding it): look again now, at most every
				// 2 s, instead of dropping its events until the next ping.
				if has && !mine && time.Since(ownedAt) > syncEventsOwnedRefresh {
					ownedAt = time.Now()
					if refreshed, err := syncOwnedFolderSet(svc, d.user.ID); err == nil {
						owned = refreshed
						root, mine = owned[folderID]
					}
				}
				if !has || !mine {
					continue
				}
				_ = conn.SetWriteDeadline(time.Now().Add(WSWriteDeadline))
				if err := conn.WriteJSON(fbsync.PublicEvent(ev, root)); err != nil {
					return 0, nil
				}
			case <-pingTicker.C:
				// Re-fetch the owner's folder set on the same cadence as the
				// ping, so a folder created after this connection was opened
				// starts getting its events forwarded within one ping period
				// instead of only after the client reconnects. A transient
				// list error just keeps the previous (still valid) set.
				if refreshed, err := syncOwnedFolderSet(svc, d.user.ID); err == nil {
					owned = refreshed
				}
				_ = conn.SetWriteDeadline(time.Now().Add(WSWriteDeadline))
				if err := conn.WriteMessage(websocket.PingMessage, nil); err != nil {
					return 0, nil
				}
			case <-closed:
				return 0, nil
			case <-r.Context().Done():
				return 0, nil
			}
		}
	})
}

// syncEngineStatusHandler and syncEngineRestartHandler are admin-only: they
// report/control the Syncthing sidecar process itself, not any one user's
// folders.
// syncServerDeviceHandler gives any signed-in user what their app needs to
// reach this server's Syncthing: its device ID and the port it listens on.
// /engine/status carries both too but is admin-only, so a non-admin user's
// app could never start syncing. Only the server's own ID: never a paired
// device's (see redactDevice), and the port is this server's, not a
// device's — neither says anything about anyone else.
//
// The port matters because a device added without an address is "dynamic":
// the two sides then depend on local broadcast, the public discovery
// servers or a public relay to find each other. The client pairs the port
// with the host it already types to reach the API.
func syncServerDeviceHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := svc.EngineStatus().DeviceID
		if id == "" {
			return http.StatusServiceUnavailable, errors.New("sync engine not ready")
		}
		port := svc.SyncListenPort(r.Context())
		return renderJSON(w, r, map[string]any{
			"deviceId": id,
			"syncPort": port,
			// This server carries sync over its own HTTPS too (sync_tunnel.go).
			"tunnel": true,
			// Empty unless this deployment says otherwise, and then the
			// client uses it as given instead of guessing — see
			// settings.Server.SyncAddress.
			"syncAddress": syncDialAddress(d.server.SyncAddress, port),
		})
	})
}

// syncDialAddress turns the configured sync address into one Syncthing
// accepts, or "" when nothing is configured and the app should keep pairing
// the API's own host with the port. A bare host takes that port; a value
// that already carries a port or a scheme is used as given, because then
// the person deploying knows something we do not — a forwarded port that
// differs from the one we listen on, or QUIC.
func syncDialAddress(configured string, port int) string {
	host := strings.TrimSpace(configured)
	switch {
	case host == "":
		return ""
	case strings.Contains(host, "://"):
		return host
	case net.ParseIP(host) != nil && strings.Contains(host, ":"):
		// A literal IPv6 needs brackets before a port is appended, or the
		// last group reads as the port and Syncthing rejects the device.
		return "tcp://[" + host + "]:" + strconv.Itoa(port)
	case strings.Contains(host, ":"):
		// "host:port" or "[v6]:port" — a port was given, so ours is wrong.
		return "tcp://" + host
	default:
		return "tcp://" + host + ":" + strconv.Itoa(port)
	}
}

func syncEngineStatusHandler(svc *fbsync.Service) handleFunc {
	return withAdmin(func(w http.ResponseWriter, r *http.Request, _ *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		return renderJSON(w, r, svc.EngineStatus())
	})
}

func syncEngineLogsHandler(svc *fbsync.Service) handleFunc {
	return withAdmin(func(w http.ResponseWriter, r *http.Request, _ *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		return renderJSON(w, r, svc.EngineLogs())
	})
}

func syncEngineRestartHandler(svc *fbsync.Service) handleFunc {
	return withAdmin(func(_ http.ResponseWriter, r *http.Request, _ *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		if err := svc.RestartEngine(r.Context()); err != nil {
			return http.StatusInternalServerError, err
		}
		return http.StatusNoContent, nil
	})
}

func syncDeviceDeleteHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		id := mux.Vars(r)["id"]
		if err := svc.RevokeDevice(r.Context(), d.user.ID, id); err != nil {
			return syncErrToStatus(err), err
		}
		sharingMgr.Kick()
		return http.StatusNoContent, nil
	})
}

// syncPairingCodeHandler issues a short-lived pairing code for the logged-in
// user. Requires a session, like syncDevicesHandler/syncDeviceDeleteHandler
// below — syncPairDeviceHandler is the only /api/sync/devices/* endpoint
// that does NOT (see its own doc comment for why).
func syncPairingCodeHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		token, err := svc.IssuePairingCode(d.user.ID)
		if err != nil {
			return http.StatusInternalServerError, err
		}
		return renderJSON(w, r, struct {
			Code      string `json:"code"`
			ExpiresAt string `json:"expiresAt"`
		}{Code: token.Code, ExpiresAt: token.ExpiresAt.Format(timeFormatISO8601)})
	})
}

type pairDeviceBody struct {
	Code     string `json:"code"`
	DeviceID string `json:"deviceId"`
	Name     string `json:"name"`
	Platform string `json:"platform"`
}

// syncPairDeviceHandler completes a pairing flow. Deliberately NOT wrapped in
// withUser: the device performing this call has no filebrowser session of
// its own yet — the pairing code itself (single-use, short-lived, opaque) is
// what authorizes it, exactly like a device wouldn't need to already be
// logged in to redeem an invite code.
func syncPairDeviceHandler(svc *fbsync.Service) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		if r.Body == nil {
			return http.StatusBadRequest, fberrors.ErrEmptyRequest
		}
		var body pairDeviceBody
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			return http.StatusBadRequest, err
		}
		if body.Code == "" || body.DeviceID == "" {
			return http.StatusBadRequest, errors.New("code and deviceId are required")
		}

		link, err := svc.PairDevice(r.Context(), body.Code, body.DeviceID, body.Name, body.Platform)
		if err != nil {
			return syncErrToStatus(err), err
		}
		// Folders shared with this user reach the new device too.
		sharingMgr.Kick()
		return renderJSON(w, r, redactDevice(link))
	}
}

const timeFormatISO8601 = "2006-01-02T15:04:05Z07:00"

// auditEntryResponse is an audit entry plus the owner's username, which only
// the http layer can resolve (the sync package never reads the users store).
type auditEntryResponse struct {
	*fbsync.AuditEntry
	Owner string `json:"owner,omitempty"`
}

// syncAuditHandler lists recent sync actions, newest first: the caller's own
// for everyone, every user's (?all=1) for admins only.
func syncAuditHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		all := r.URL.Query().Get("all") == "1"
		if all && !d.user.Perm.Admin {
			return http.StatusForbidden, nil
		}
		limit, _ := strconv.Atoi(r.URL.Query().Get("limit"))

		entries, err := svc.ListAudit(d.user.ID, all, limit)
		if err != nil {
			return syncErrToStatus(err), err
		}

		names := map[uint]string{}
		res := make([]auditEntryResponse, len(entries))
		for i, e := range entries {
			name, ok := names[e.OwnerUserID]
			if !ok {
				if u, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, e.OwnerUserID); err == nil {
					name = u.Username
				}
				names[e.OwnerUserID] = name
			}
			res[i] = auditEntryResponse{AuditEntry: e, Owner: name}
		}
		return renderJSON(w, r, res)
	})
}

// syncDiskAlertsHandler lists, for admins, every folder (any owner) the disk
// monitor currently holds paused because its external disk is missing.
func syncDiskAlertsHandler(svc *fbsync.Service) handleFunc {
	return withAdmin(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		alerts, err := svc.DiskAlerts()
		if err != nil {
			return syncErrToStatus(err), err
		}
		type alertResponse struct {
			fbsync.DiskAlert
			Owner string `json:"owner,omitempty"`
		}
		res := make([]alertResponse, len(alerts))
		for i, a := range alerts {
			res[i] = alertResponse{DiskAlert: a}
			if u, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, a.OwnerUserID); err == nil {
				res[i].Owner = u.Username
			}
		}
		return renderJSON(w, r, res)
	})
}

// syncOrphanDevicesHandler tells an admin how many devices the sync engine
// is configured to talk to that no user's DeviceLink claims any more, and
// removes them on DELETE. Only the count crosses the wire: a real device ID
// never appears in an API response (same invariant as redactDevice), and
// nobody needs one to clean up after a device that belongs to no one.
func syncOrphanDevicesHandler(svc *fbsync.Service) handleFunc {
	return withAdmin(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		if r.Method == http.MethodDelete {
			removed, err := svc.RemoveOrphanDevices(r.Context(), d.user.ID)
			if err != nil {
				return syncErrToStatus(err), err
			}
			return renderJSON(w, r, map[string]any{"removed": removed})
		}
		count, err := svc.CountOrphanDevices(r.Context())
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, map[string]any{"count": count})
	})
}
