package fbhttp

import (
	"errors"
	"net/http"
	"net/url"
	"os"

	"github.com/gorilla/mux"

	"github.com/brunoamaral507/file-browser-sync/server/backup"
)

// backupStatusHandler lists the automatic backups for the admin page
// (503 when the server runs without a backup directory).
var backupStatusHandler = withAdmin(func(w http.ResponseWriter, r *http.Request, _ *data) (int, error) {
	if backup.Default == nil {
		return http.StatusServiceUnavailable, errors.New("backups not configured")
	}
	return renderJSON(w, r, backup.Default.Status())
})

// backupNowHandler takes a backup at once.
var backupNowHandler = withAdmin(func(w http.ResponseWriter, r *http.Request, _ *data) (int, error) {
	if backup.Default == nil {
		return http.StatusServiceUnavailable, errors.New("backups not configured")
	}
	info, err := backup.Default.Now()
	if err != nil {
		return http.StatusInternalServerError, err
	}
	return renderJSON(w, r, info)
})

// backupDownloadHandler sends one backup, for a copy kept off this machine.
// The name is matched against the backups found, never used as a path.
var backupDownloadHandler = withAdmin(func(w http.ResponseWriter, r *http.Request, _ *data) (int, error) {
	if backup.Default == nil {
		return http.StatusServiceUnavailable, errors.New("backups not configured")
	}
	name := mux.Vars(r)["name"]
	f, fi, err := backup.Default.Open(name)
	if errors.Is(err, os.ErrNotExist) {
		return http.StatusNotFound, nil
	}
	if err != nil {
		return http.StatusInternalServerError, err
	}
	defer f.Close()
	w.Header().Set("Content-Disposition", "attachment; filename*=utf-8''"+url.PathEscape(name))
	w.Header().Set("Content-Type", "application/gzip")
	w.Header().Set("Cache-Control", "no-store")
	http.ServeContent(w, r, name, fi.ModTime(), f)
	return 0, nil
})
