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
// It runs after the handler, on what the handler left in d.touched: the
// request's own path is not enough — through a share it is not the owner's,
// and a copy or move lands somewhere else, maybe in another person's files.
func noticingSyncWrites(syncService *fbsync.Service, fn handleFunc) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		status, err := fn(w, r, d)
		for _, t := range d.touched {
			// Folder sizes: even a failed write may have changed something.
			ForgetDirSize(t.disk)
			// Only on success: a refused write changed nothing, and a failed
			// one is not something to go looking for.
			if err == nil && status < http.StatusMultipleChoices {
				syncService.NoticeLocalChange(r.Context(), t.owner, t.path)
			}
		}
		return status, err
	}
}
