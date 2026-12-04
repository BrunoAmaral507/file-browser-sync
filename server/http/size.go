package fbhttp

import (
	"errors"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"time"

	"github.com/spf13/afero"
)

// folderSize is how much a folder holds, for "Baixar neste computador:
// Tudo / Só o que eu abrir" in the desktop app.
type folderSize struct {
	Bytes int64 `json:"bytes"`
	Files int   `json:"files"`
	// Partial: the walk stopped at the time limit; Bytes is a lower bound.
	Partial bool `json:"partial"`
}

// sizeWalkLimit keeps a huge folder from tying up a request.
var sizeWalkLimit = 8 * time.Second

var errSizeLimit = errors.New("size walk limit")

// sizeHandler: GET /api/size/{path} — total bytes and files under a
// folder of the user's own scope (rules apply; old versions, the Lixeira
// and Syncthing's own files are not counted).
var sizeHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	root := path.Clean("/" + r.URL.Path)
	if !d.Check(root) {
		return http.StatusForbidden, nil
	}
	info, err := d.user.Fs.Stat(root)
	if err != nil {
		return errToStatus(err), err
	}
	if !info.IsDir() {
		return renderJSON(w, r, folderSize{Bytes: info.Size(), Files: 1})
	}
	deadline := time.Now().Add(sizeWalkLimit)
	var out folderSize
	err = afero.Walk(d.user.Fs, root, func(p string, fi os.FileInfo, err error) error {
		if err != nil {
			return nil // unreadable entry: skip it, keep counting
		}
		if time.Now().After(deadline) {
			return errSizeLimit
		}
		if fi.IsDir() {
			if fi.Name() == ".stversions" || !d.Check(p) {
				return filepath.SkipDir
			}
			return nil
		}
		name := fi.Name()
		if name == ".stignore" || name == ".stfolder" || !d.Check(p) ||
			len(name) > 10 && name[:10] == ".syncthing" {
			return nil
		}
		out.Bytes += fi.Size()
		out.Files++
		return nil
	})
	if errors.Is(err, errSizeLimit) {
		out.Partial = true
	} else if err != nil {
		return http.StatusInternalServerError, err
	}
	return renderJSON(w, r, out)
})
