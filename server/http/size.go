package fbhttp

import (
	"context"
	"net/http"
	"path"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/spf13/afero"
)

// folderSize is how much a folder holds: the listing's size column and
// "Baixar neste computador: Tudo / Só o que eu abrir" in the desktop app.
type folderSize struct {
	Bytes int64 `json:"bytes"`
	Files int   `json:"files"`
	// Partial: the walk stopped at the time limit; Bytes is a lower bound.
	Partial bool `json:"partial"`
	// Children (?children=1): each subfolder by name, from the same walk.
	Children map[string]folderSize `json:"children,omitempty"`
}

// sizeWalkLimit keeps a huge folder from tying up a request.
var sizeWalkLimit = 8 * time.Second

// sizeHandler: GET /api/size/{path} — total bytes and files under a
// folder of the user's own scope (rules apply; old versions, the Lixeira
// and Syncthing's own files are not counted). With ?children=1 it also
// returns every subfolder's size, so a listing costs one walk, not one per
// folder (on a spinning disk, parallel walks also make the head jump).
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
	walk := sizeWalk{d: d, ctx: r.Context(), deadline: time.Now().Add(sizeWalkLimit)}
	if r.URL.Query().Get("children") == "" {
		return renderJSON(w, r, walk.dir(root, nil))
	}
	children := map[string]folderSize{}
	out := walk.dir(root, func(name string, s folderSize) {
		// Never reached before the time ran out: no number to show yet.
		if !(s.Partial && s.Files == 0) {
			children[name] = s
		}
	})
	out.Children = children
	return renderJSON(w, r, out)
})

type sizeWalk struct {
	d        *data
	ctx      context.Context
	deadline time.Time
}

func (w *sizeWalk) expired() bool {
	return time.Now().After(w.deadline) || w.ctx.Err() != nil
}

// dir adds up p. Every folder walked to the end is remembered (dirSizes),
// so a partial walk is not wasted: asking again continues where it
// stopped. With onChild, each subfolder is reported and the walk goes on
// past the time limit to pick up the ones already remembered.
func (w *sizeWalk) dir(p string, onChild func(string, folderSize)) folderSize {
	disk := w.d.diskPath(p)
	if s, ok := dirSizes.get(disk, w.d.user.ID); ok && onChild == nil {
		return s
	}
	if w.expired() && onChild == nil {
		return folderSize{Partial: true}
	}
	entries, err := afero.ReadDir(w.d.user.Fs, p)
	if err != nil {
		return folderSize{} // unreadable: counts as empty, as before
	}
	var out folderSize
	for _, fi := range entries {
		child := path.Join(p, fi.Name())
		if !w.d.Check(child) {
			continue
		}
		if fi.IsDir() {
			if fi.Name() == ".stversions" {
				continue
			}
			sub := w.dir(child, nil)
			out.Bytes += sub.Bytes
			out.Files += sub.Files
			if onChild != nil {
				onChild(fi.Name(), sub)
			}
			if sub.Partial {
				out.Partial = true
				if onChild == nil {
					return out
				}
			}
			continue
		}
		name := fi.Name()
		if name == ".stignore" || name == ".stfolder" || strings.HasPrefix(name, ".syncthing") {
			continue
		}
		out.Bytes += fi.Size()
		out.Files++
	}
	if !out.Partial {
		dirSizes.put(disk, w.d.user.ID, out)
	}
	return out
}

// diskPath is where p is on the server's disk: the same for the owner and
// for someone reaching it through a share, and what sync reports changes in.
func (d *data) diskPath(p string) string {
	return filepath.Join(d.server.Root, filepath.Join("/", d.user.Scope), filepath.FromSlash(d.scopePath(p)))
}

// dirSizes remembers folder sizes in memory (they are cheap to walk again
// and a stored number would go stale while the server is down). An entry
// goes when anything under it changes through this server or Syncthing
// (ForgetDirSize), or after dirSizeTTL: a write over Samba tells no one.
var dirSizes = &dirSizeCache{ttl: dirSizeTTL, m: map[string]map[uint]folderSize{}, at: map[string]time.Time{}}

const dirSizeTTL = 10 * time.Minute

type dirSizeCache struct {
	mu  sync.Mutex
	ttl time.Duration
	// disk path → user: rules hide different files from different people.
	m  map[string]map[uint]folderSize
	at map[string]time.Time
}

func (c *dirSizeCache) get(disk string, uid uint) (folderSize, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	s, ok := c.m[disk][uid]
	if !ok || time.Since(c.at[disk]) > c.ttl {
		return folderSize{}, false
	}
	return s, true
}

func (c *dirSizeCache) put(disk string, uid uint, s folderSize) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.m[disk] == nil || time.Since(c.at[disk]) > c.ttl {
		c.m[disk] = map[uint]folderSize{}
		c.at[disk] = time.Now()
	}
	c.m[disk][uid] = s
}

// ForgetDirSize drops what is remembered for disk, every folder inside it
// and every folder above it (they all contain the change).
func ForgetDirSize(disk string) {
	c := dirSizes
	disk = filepath.Clean(disk)
	c.mu.Lock()
	defer c.mu.Unlock()
	for p, at := range c.at {
		if p == disk || pathUnder(p, disk) || pathUnder(disk, p) || time.Since(at) > c.ttl {
			delete(c.m, p)
			delete(c.at, p)
		}
	}
}

func pathUnder(p, dir string) bool {
	if !strings.HasSuffix(dir, string(filepath.Separator)) {
		dir += string(filepath.Separator)
	}
	return strings.HasPrefix(p, dir)
}
