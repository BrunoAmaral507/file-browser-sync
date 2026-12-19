package fbhttp

import (
	"net/http"

	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

// noticingSyncWrites wraps a handler that writes files and, once it has
// succeeded, points Syncthing at what changed — see
// sync.Service.NoticeLocalChange for why the folder watcher is not enough
// on a Docker Desktop bind mount.
//
// One wrapper for every writing route (the owner's and the ones reached
// through a share) rather than a call at the end of each handler: the
// handlers are the same functions in both cases, every one of them has
// several success paths, and a new writing route would otherwise have to
// remember this on its own.
//
// It runs after the handler, with the same *data the handler itself got —
// which for a shared route is already the OWNER's, swapped in by
// sharedRoute, so the folder lookup lands on the person whose folder it
// actually is.
func noticingSyncWrites(syncService *fbsync.Service, fn handleFunc) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		status, err := fn(w, r, d)
		// Folder sizes: even a failed write may have changed something.
		// shortcut: a move into another person's share (crossPatch) forgets
		// the wrong place for the destination; dirSizeTTL catches it.
		if d != nil && d.user != nil {
			ForgetDirSize(d.diskPath(r.URL.Path))
			if dst := r.URL.Query().Get("destination"); dst != "" {
				ForgetDirSize(d.diskPath(dst))
			}
		}
		// Only on success: a refused write changed nothing, and a failed
		// one is not something to go looking for.
		if err != nil || status >= http.StatusMultipleChoices {
			return status, err
		}
		if d == nil || d.user == nil {
			return status, err
		}
		syncService.NoticeLocalChange(r.Context(), d.user.ID, d.scopePath(r.URL.Path))
		// A copy or a move (PATCH ?action=&destination=) changed a second
		// place, usually in another folder entirely — without this the
		// file would arrive at the devices only as a deletion.
		if dst := r.URL.Query().Get("destination"); dst != "" {
			syncService.NoticeLocalChange(r.Context(), d.user.ID, d.scopePath(dst))
		}
		return status, err
	}
}
