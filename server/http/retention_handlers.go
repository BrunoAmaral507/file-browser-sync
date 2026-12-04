package fbhttp

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/gorilla/mux"

	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

// afterRetentionChange runs fn (the settings or a user update) and, once it
// succeeded, re-applies the retention policy in the background: to every
// user when the instance default may have changed (all), else to the user
// that was updated. A save that changes nothing about retention costs one
// cheap config PATCH per folder.
func afterRetentionChange(fn handleFunc, svc *fbsync.Service, all bool) handleFunc {
	return func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		status, err := fn(w, r, d)
		if err != nil || status >= 300 || svc == nil {
			return status, err
		}
		var userID uint
		if !all {
			if id, ok := d.raw.(uint); ok {
				userID = id
			}
		}
		go func() {
			ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
			defer cancel()
			svc.ApplyRetention(ctx, userID, all)
		}()
		// The same saves carry quota changes (users.QuotaBytes, whether
		// versions count): a raised quota releases a held folder now.
		svc.QuotaChanged()
		return status, err
	}
}

// syncRetentionHandler reports the caller's retention policy and what their
// old versions (and the deleted files among them) occupy.
func syncRetentionHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		usage, err := svc.Usage(d.user.ID)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, usage)
	})
}

// syncTrashHandler lists the caller's deleted files still kept among the old
// versions — the "Lixeira".
func syncTrashHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		items, err := svc.ListTrash(d.user.ID)
		if err != nil {
			return syncErrToStatus(err), err
		}
		if items == nil {
			items = []*fbsync.TrashItem{}
		}
		return renderJSON(w, r, items)
	})
}

type emptyTrashResponse struct {
	Files int `json:"files"`
}

// syncTrashEmptyHandler permanently deletes every deleted file in the
// caller's Lixeira (old versions of files that still exist stay).
func syncTrashEmptyHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		n, err := svc.EmptyTrash(d.user.ID)
		if err != nil {
			return syncErrToStatus(err), err
		}
		return renderJSON(w, r, &emptyTrashResponse{Files: n})
	})
}

// syncFolderVersionsPurgeHandler permanently deletes every kept version of
// one file (?path=, relative to the folder, as the versions list gives it).
func syncFolderVersionsPurgeHandler(svc *fbsync.Service) handleFunc {
	return withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if svc == nil {
			return syncNotConfigured()
		}
		path := r.URL.Query().Get("path")
		if path == "" {
			return http.StatusBadRequest, errors.New("path is required")
		}
		if err := svc.PurgeVersions(d.user.ID, mux.Vars(r)["id"], path); err != nil {
			return syncErrToStatus(err), err
		}
		return http.StatusNoContent, nil
	})
}
