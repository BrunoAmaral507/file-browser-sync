package fbhttp

import (
	"errors"
	"log"
	"net/http"
	gopath "path"
	"strconv"
	"strings"
	"syscall"

	"github.com/brunoamaral507/file-browser-sync/server/files"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/rules"
	"github.com/brunoamaral507/file-browser-sync/server/runner"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/sharing"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

type handleFunc func(w http.ResponseWriter, r *http.Request, d *data) (int, error)

type data struct {
	*runner.Runner
	settings *settings.Settings
	server   *settings.Server
	store    *storage.Storage
	user     *users.User
	raw      interface{}
	remember bool // the session's "permanecer conectado" (see withUser)

	// checkerPrefix is prepended to every path before evaluating rules. It is
	// set when the user's filesystem has been rebased onto a subdirectory (as
	// done for public shares), so that rules — which are relative to the user's
	// original scope — are still matched against the real path instead of the
	// rebased one. Empty for regular requests.
	checkerPrefix string

	// Set on /api/shared/{grant}/… requests (see applyGrant): actor is the
	// person asking (user is then the owner), grant what they reached, and
	// onlyName the one visible name when a single file was shared.
	actor    *users.User
	grant    *grants.Grant
	onlyName string

	// Set when the share was reached through a mount in the person's own
	// files ("/Viagem 2026/…", mounts.go): the mount's path, for paths
	// sent back (userPath).
	mountPrefix     string
	mountGrantIsDir bool

	// The places the request writes to, on their owner's side: its path
	// (withUser) and, for a copy or move, where it landed. noticingSyncWrites
	// reports them.
	touched []touchedPath

	// Set by refusingFormerPaths: withUser asks it about the request's path,
	// once it knows whose files that is in.
	refuseFormer func(ownerUserID uint, path string) error
}

type touchedPath struct {
	owner      uint
	path, disk string
}

func (d *data) at(p string) touchedPath {
	return touchedPath{owner: d.user.ID, path: d.scopePath(p), disk: d.diskPath(p)}
}

// Check implements rules.Checker.
func (d *data) Check(path string) bool {
	if d.onlyName != "" {
		clean := slashClean(path)
		if clean != "/" && clean != "/"+d.onlyName {
			return false
		}
	}
	// Old versions and the Lixeira are reached through their own screens and
	// limits: as plain files, a share would hand over what was deleted, and a
	// guest could destroy the owner's versions.
	for _, part := range strings.Split(slashClean(path), "/") {
		if strings.EqualFold(part, files.VersionsDir) {
			return false
		}
	}
	if d.user.HideDotfiles && rules.MatchHidden(d.rulePath(path)) {
		return false
	}

	return d.CheckRules(path)
}

// CheckRules reports whether the global and user rules allow path. Unlike
// Check, it ignores HideDotfiles: hiding dotfiles is a display preference, so
// it must not stop a user from operating on a tree that contains one.
func (d *data) CheckRules(path string) bool {
	path = d.rulePath(path)

	allow := true
	for _, rule := range d.settings.Rules {
		if rule.Matches(path, d.server.CaseInsensitiveFs) {
			allow = rule.Allow
		}
	}

	for _, rule := range d.user.Rules {
		if rule.Matches(path, d.server.CaseInsensitiveFs) {
			allow = rule.Allow
		}
	}

	return allow
}

// rulePath canonicalizes path into the form the rules are written in.
func (d *data) rulePath(path string) string {
	// Rules are written as "/"-separated virtual paths, but callers hand us
	// paths built by the OS as well as ones taken from the request: afero.Walk
	// and filepath.Join use "\" on Windows, where the filesystem also treats it
	// as a separator. Canonicalize first so the authorization decision does not
	// depend on which separator the caller happened to use.
	path = slashClean(path)

	// When the filesystem has been rebased (e.g. a public share rooted at a
	// subdirectory), the incoming path is relative to that root. Resolve it
	// back to the user's original scope before matching rules, otherwise rules
	// targeting paths below the share root would be silently bypassed.
	if d.checkerPrefix != "" {
		path = gopath.Join(d.checkerPrefix, path)
	}

	return path
}

func handle(fn handleFunc, prefix string, store *storage.Storage, server *settings.Server) http.Handler {
	handler := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		for k, v := range globalHeaders {
			w.Header().Set(k, v)
		}

		settings, err := store.Settings.Get()
		if err != nil {
			log.Fatalf("ERROR: couldn't get settings: %v\n", err)
			return
		}

		status, err := fn(w, r, &data{
			Runner:   &runner.Runner{Enabled: server.EnableExec, Settings: settings},
			store:    store,
			settings: settings,
			server:   server,
		})

		if status >= 400 || err != nil {
			ip := clientIP(r, server)
			log.Printf("%s: %v %s %v", r.URL.Path, status, ip, err)
		}

		if status != 0 {
			// A full quota says by how much, so the web can tell the person
			// ("needs 9 MB, 5 MB free") instead of a bare 507. Headers, not
			// the body, so every client that reads the body is unaffected.
			var exceeded *quota.ExceededError
			if errors.As(err, &exceeded) {
				w.Header().Set("X-Quota-Needed", strconv.FormatUint(exceeded.Needed, 10))
				w.Header().Set("X-Quota-Available", strconv.FormatUint(exceeded.Available, 10))
				w.Header().Set("X-Quota-Limit", strconv.FormatUint(exceeded.Quota, 10))
				if exceeded.Reason != "" {
					w.Header().Set("X-Quota-Reason", exceeded.Reason)
				}
			}
			// The server's own disk, not the person's quota: a different
			// message (nothing they can delete fixes it — the admin must).
			if errors.Is(err, syscall.ENOSPC) {
				w.Header().Set("X-Disk-Full", "1")
			}
			txt := http.StatusText(status)
			if status == http.StatusBadRequest && err != nil {
				txt += " (" + err.Error() + ")"
			}
			// Lets the clients tell this 409 from "that name already exists".
			if errors.Is(err, fbsync.ErrFolderOverlap) || errors.Is(err, sharing.ErrNested) {
				txt += " (folder already synced)"
			}
			if errors.Is(err, fbsync.ErrHoldsSyncedFolder) {
				txt += " (synced folder)"
			}
			if errors.Is(err, fbsync.ErrFormerPath) {
				txt += " (former synced path)"
			}
			// Said in the body too, for clients that read only the body
			// (the apps): the server's storage, not the person's quota.
			if errors.Is(err, syscall.ENOSPC) {
				txt += " (" + fbsync.ServerStorageUnavailable + ")"
			}
			http.Error(w, strconv.Itoa(status)+" "+txt, status)
			return
		}
	})

	return stripPrefix(prefix, handler)
}
