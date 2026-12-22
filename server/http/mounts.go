package fbhttp

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"os"
	gopath "path"
	"path/filepath"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/mux"
	"github.com/spf13/afero"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/files"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/groups"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

// What others shared with a user shows in the user's own files, ownCloud
// style: each shared item is a "mount" at the root of their files
// ("/Viagem 2026"), a folder or file like any other, only marked as shared.
// A request whose first path segment is a mount is answered through the
// share (applyGrant: the owner's files, cut to the share's mode), so the
// web and the apps reach it at /api/resources/Viagem 2026/… with no
// special address. A real entry of the user's own with the same name
// always wins; the mount is then named "<nome> (de <dono>)".

type mount struct {
	Name      string
	Grant     *grants.Grant
	OwnerName string
}

// reachable is one share that reaches a user, with the owner's name
// already resolved — everything about a mount that does NOT depend on
// what is in the person's own folder right now.
type reachable struct {
	grant     *grants.Grant
	ownerName string
}

// Working out what reaches a person reads every grant on the server,
// every user, and one Users.Get per grant — and the root listing needs it
// on every single load, which a file browser does constantly. So it is
// held briefly, keyed by the grant/group change counters: any share made
// or revoked, anywhere, drops it at once, and no call site has to
// remember to invalidate (a rename moves grants, deleting a file or a
// user drops them — several paths, easy to miss one).
//
// The NAMES are not cached: a mount is renamed "<nome> (de <dono>)" when
// the person already has something called that, and that depends on their
// folder as it is this instant. One ReadDir is cheap; the rest was not.
const mountsCacheTTL = 5 * time.Second

type reachableCacheEntry struct {
	at      time.Time
	version uint64
	list    []reachable
}

var mountsCache struct {
	sync.Mutex
	byUser map[uint]reachableCacheEntry
}

// sharingVersion changes whenever any grant or group does.
func sharingVersion() uint64 {
	return grants.Version.Load() + groups.Version.Load()
}

func reachableFor(d *data) []reachable {
	version := sharingVersion()
	mountsCache.Lock()
	if e, ok := mountsCache.byUser[d.user.ID]; ok &&
		e.version == version && time.Since(e.at) < mountsCacheTTL {
		mountsCache.Unlock()
		return e.list
	}
	mountsCache.Unlock()

	list := readReachableFor(d)

	mountsCache.Lock()
	if mountsCache.byUser == nil {
		mountsCache.byUser = map[uint]reachableCacheEntry{}
	}
	mountsCache.byUser[d.user.ID] = reachableCacheEntry{time.Now(), version, list}
	mountsCache.Unlock()
	return list
}

func readReachableFor(d *data) []reachable {
	groupIDs, err := d.store.Groups.IDsWithMember(d.user.ID)
	if err != nil {
		return nil
	}
	list, err := d.store.Grants.ForRecipient(d.user.ID, groupIDs)
	if err != nil || len(list) == 0 {
		return nil
	}
	sort.Slice(list, func(i, j int) bool { return list[i].ID < list[j].ID })
	names, _ := userNames(d)
	seen := map[uint]bool{}
	out := []reachable{}
	for _, g := range list {
		if seen[g.ID] {
			continue
		}
		seen[g.ID] = true
		owner, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, g.OwnerUserID)
		if err != nil || !owner.Perm.Share || !owner.Perm.Download {
			continue
		}
		out = append(out, reachable{grant: g, ownerName: names[g.OwnerUserID]})
	}
	return out
}

// mountsFor lists what reaches d.user (directly or through a group), each
// with its name at the root — stable: by grant ID, collisions renamed.
func mountsFor(d *data) []mount {
	list := reachableFor(d)
	if len(list) == 0 {
		return nil
	}
	taken := map[string]bool{}
	if entries, err := afero.ReadDir(d.user.Fs, "/"); err == nil {
		for _, e := range entries {
			taken[e.Name()] = true
		}
	}
	// Nor does another share take a name still in use by someone's phone.
	for _, r := range list {
		for _, n := range reservedNames(d, r.grant) {
			taken[n] = true
		}
	}
	out := []mount{}
	for _, r := range list {
		names := r.mountNames(r.grant.Name())
		name := names[0]
		if taken[name] {
			name = names[1]
		}
		if taken[name] {
			name = names[2]
		}
		taken[name] = true
		out = append(out, mount{Name: name, Grant: r.grant, OwnerName: r.ownerName})
	}
	return out
}

// mountNames are the names a share called name may show under, by preference.
func (r *reachable) mountNames(name string) [3]string {
	return [3]string{
		name,
		fmt.Sprintf("%s (de %s)", name, r.ownerName),
		fmt.Sprintf("%s (de %s %d)", name, r.ownerName, r.grant.ID),
	}
}

// reservedNames are g's former names, while a folder in it still syncs.
func reservedNames(d *data, g *grants.Grant) []string {
	if len(g.FormerNames) == 0 {
		return nil
	}
	folders, err := d.store.Sync.ForUser(g.OwnerUserID).ListFolders()
	if err != nil {
		return g.FormerNames
	}
	for _, f := range folders {
		if p := fbsync.CleanFolderPath(f.PathRelative); p == g.Path || strings.HasPrefix(p, g.Path+"/") {
			return g.FormerNames
		}
	}
	return nil
}

// formerMount reports whether p (a path findMount does not resolve) is in a
// share under the name it had before its owner renamed the folder: a write
// there must not land in the person's own files.
func formerMount(d *data, p string) bool {
	seg, _ := splitFirst(p)
	if _, err := d.user.Fs.Stat("/" + seg); seg == "" || err == nil {
		return false
	}
	for _, r := range reachableFor(d) {
		for _, n := range reservedNames(d, r.grant) {
			if names := r.mountNames(n); slices.Contains(names[:], seg) {
				return true
			}
		}
	}
	return false
}

// mountableCtxKey marks the routes a mount can answer (the file routes);
// the value names the mux var holding the path ("" = the URL path).
type mountableCtxKey struct{}

// mountable lets withUser resolve mounts on this route.
func mountable(h http.Handler, pathVar string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h.ServeHTTP(w, r.WithContext(context.WithValue(r.Context(), mountableCtxKey{}, pathVar)))
	})
}

// splitFirst: "/Viagem 2026/a/b" → ("Viagem 2026", "/a/b").
func splitFirst(p string) (string, string) {
	p = strings.TrimPrefix(slashClean(p), "/")
	if p == "" {
		return "", "/"
	}
	seg, rest, _ := strings.Cut(p, "/")
	return seg, "/" + rest
}

// findMount resolves the first segment of p (a path in d.user's own
// namespace) to a mount, unless it is a real entry of theirs.
func findMount(d *data, p string) (*mount, string) {
	seg, rest := splitFirst(p)
	if seg == "" {
		return nil, ""
	}
	if _, err := d.user.Fs.Stat("/" + seg); err == nil {
		return nil, ""
	}
	for _, m := range mountsFor(d) {
		if m.Name == seg {
			m := m
			return &m, rest
		}
	}
	return nil, ""
}

// pathInMount is where rest (inside mount m) is in the rebased Fs that
// applyGrant sets up: the same for a folder; for a single file, its own
// name in its folder.
func pathInMount(m *mount, rest string) string {
	if !m.Grant.IsDir {
		return "/" + gopath.Base(m.Grant.Path) + strings.TrimSuffix(rest, "/")
	}
	return rest
}

// applyMount switches d to the share when the request's path is in a
// mount; returns the request to hand on (path rewritten) or a status.
func applyMount(d *data, r *http.Request) (*http.Request, int, error) {
	pathVar, ok := r.Context().Value(mountableCtxKey{}).(string)
	if !ok {
		return r, 0, nil
	}
	p := r.URL.Path
	if pathVar != "" {
		p = "/" + mux.Vars(r)[pathVar]
	}
	m, rest := findMount(d, p)
	if m == nil {
		if d.refuseFormer != nil && formerMount(d, p) {
			return r, http.StatusServiceUnavailable, fbsync.ErrFormerPath
		}
		return r, 0, nil
	}
	if status, err := applyGrant(d, m.Grant.ID); status != 0 {
		return r, status, err
	}
	d.mountPrefix = "/" + m.Name
	d.mountGrantIsDir = m.Grant.IsDir
	inner := pathInMount(m, rest)
	// "New folder" is a POST to a path ending in "/".
	if m.Grant.IsDir && strings.HasSuffix(p, "/") && !strings.HasSuffix(inner, "/") {
		inner += "/"
	}
	if pathVar != "" {
		vars := mux.Vars(r)
		nv := make(map[string]string, len(vars))
		for k, v := range vars {
			nv[k] = v
		}
		nv[pathVar] = strings.TrimPrefix(inner, "/")
		return mux.SetURLVars(r, nv), 0, nil
	}
	r2 := r.Clone(r.Context())
	r2.URL.Path = inner
	r2.URL.RawPath = ""
	return r2, 0, nil
}

// userPath turns a path in the rebased Fs of a mount back into the
// person's own namespace ("/x" → "/Viagem 2026/x"), for paths sent back.
func (d *data) userPath(p string) string {
	if d.mountPrefix == "" {
		return p
	}
	if !d.mountGrantIsDir {
		// A single file: its folder is not shown, only the file.
		return d.mountPrefix
	}
	return gopath.Join(d.mountPrefix, p)
}

// addMounts lists the mounts in the root folder of the person's files.
func addMounts(d *data, root *files.FileInfo) {
	for _, m := range mountsFor(d) {
		owner, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, m.Grant.OwnerUserID)
		if err != nil {
			continue
		}
		stat, err := owner.Fs.Stat(m.Grant.Path)
		if err != nil {
			continue
		}
		// A file is "expanded" only to learn its type (its icon); a folder
		// is not listed here.
		item, err := files.NewFileInfo(&files.FileOptions{
			Fs:      owner.Fs,
			Path:    m.Grant.Path,
			Expand:  !stat.IsDir(),
			Checker: allowAll{},
		})
		if err != nil {
			continue
		}
		item.Path, item.Name = "/"+m.Name, m.Name
		item.Shared = &files.SharedMark{Owner: m.OwnerName, Mode: m.Grant.Mode, GrantID: m.Grant.ID}
		if gid := m.Grant.GranteeGroupID; gid != 0 {
			if g, err := d.store.Groups.Get(gid); err == nil {
				item.Shared.Group = g.Name
			}
		}
		if item.IsDir {
			item.Size = 0
			root.NumDirs++
		} else {
			root.NumFiles++
		}
		root.Items = append(root.Items, item)
	}
}

// allowAll: the mount itself was already allowed by its owner's share.
type allowAll struct{}

func (allowAll) Check(string) bool { return true }

// copyAcross copies src (in from) to dst (in to), folders recursively —
// moving between the person's own files and a share (two different file
// systems; MoveFile and Copy only work inside one).
// beforeReplace gets each existing file about to be overwritten. The sync
// engine's own files are left out: the versions stay with who owned them.
func copyAcross(from afero.Fs, src string, to afero.Fs, dst string, fileMode, dirMode os.FileMode, beforeReplace func(string) error) error {
	return afero.Walk(from, src, func(p string, info os.FileInfo, err error) error {
		if err != nil {
			return err
		}
		if files.IsInternalName(info.Name()) {
			if info.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		target := gopath.Join(dst, strings.TrimPrefix(filepath.ToSlash(p), src))
		if info.IsDir() {
			return to.MkdirAll(target, dirMode)
		}
		in, err := from.Open(p)
		if err != nil {
			return err
		}
		defer in.Close()
		if err := to.MkdirAll(gopath.Dir(target), dirMode); err != nil {
			return err
		}
		if existing, statErr := to.Stat(target); statErr == nil && !existing.IsDir() {
			if err := beforeReplace(target); err != nil {
				return err
			}
		}
		out, err := to.OpenFile(target, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, fileMode)
		if err != nil {
			return err
		}
		if _, err := io.Copy(out, in); err != nil {
			out.Close()
			return err
		}
		return out.Close()
	})
}

// keepVersionsLeftBehind takes the files already moved away out of src and
// hands what is left — the old versions copyAcross does not carry — to the
// owner's Lixeira, or removing src would destroy them.
func keepVersionsLeftBehind(d *data, syncService *fbsync.Service, src string) error {
	left := false
	err := afero.Walk(d.user.Fs, src, func(p string, info os.FileInfo, err error) error {
		switch {
		case err != nil:
			return err
		case info.IsDir() && info.Name() == files.VersionsDir:
			left = true
			return filepath.SkipDir
		case info.IsDir():
			return nil
		}
		return d.user.Fs.Remove(p)
	})
	if err != nil || !left {
		return err
	}
	return syncService.TrashBeforeDelete(d.user.ID, d.scopePath(src), true)
}

// patchTarget works out where a copy/move destination dst (a path in the
// person's own namespace) lands, compared with the source's side (d):
// - same side: target nil, inner = dst as a path in d's file system;
// - another side: target = a request context for that side.
func patchTarget(d *data, dst string) (*data, string, int, error) {
	person := d.user
	if d.actor != nil {
		person = d.actor
	}
	td := &data{Runner: d.Runner, settings: d.settings, server: d.server, store: d.store}
	self, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, person.ID)
	if err != nil {
		return nil, "", http.StatusInternalServerError, err
	}
	td.user = self
	inner := dst
	if m, rest := findMount(td, dst); m != nil {
		if status, err := applyGrant(td, m.Grant.ID); status != 0 {
			return nil, "", status, err
		}
		td.mountPrefix, td.mountGrantIsDir = "/"+m.Name, m.Grant.IsDir
		inner = pathInMount(m, rest)
	} else if formerMount(td, dst) {
		return nil, "", http.StatusServiceUnavailable, fbsync.ErrFormerPath
	}
	sameSide := (d.grant == nil && td.grant == nil) ||
		(d.grant != nil && td.grant != nil && d.grant.ID == td.grant.ID)
	if sameSide {
		return nil, inner, 0, nil
	}
	return td, inner, 0, nil
}

// crossPatch copies or moves src (on d's side) to dst (on target's side):
// each side's permissions, rules, quota and versions are its owner's.
func crossPatch(r *http.Request, d *data, src string, target *data, dst, action string, syncService *fbsync.Service) (int, error) {
	if src == "/" || dst == "/" || !d.Check(src) || !target.Check(dst) {
		return http.StatusForbidden, nil
	}
	if action != "copy" && action != "rename" {
		return http.StatusBadRequest, fberrors.ErrInvalidRequestParams
	}
	if !target.user.Perm.Create || (action == "rename" && (!d.user.Perm.Rename || !d.user.Perm.Delete)) {
		return http.StatusForbidden, nil
	}
	if action == "rename" {
		if err := syncService.RefuseIfSynced(d.user.ID, d.scopePath(src)); err != nil {
			return errToStatus(err), err
		}
	}
	override := r.URL.Query().Get("override") == "true"
	if r.URL.Query().Get("rename") == "true" {
		dst = addVersionSuffix(dst, target.user.Fs)
	} else if _, err := target.user.Fs.Stat(dst); err == nil {
		if !override {
			return http.StatusConflict, nil
		}
		if !target.user.Perm.Modify {
			return http.StatusForbidden, nil
		}
	}
	if err := syncService.RefuseFormerPath(target.user.ID, target.scopePath(dst)); err != nil {
		return errToStatus(err), err
	}
	if err := checkDescendantsAcross(d, src, target, dst); err != nil {
		return errToStatus(err), err
	}
	var size int64
	_ = afero.Walk(d.user.Fs, src, func(_ string, info os.FileInfo, err error) error {
		if err == nil && !info.IsDir() {
			size += info.Size()
		}
		return nil
	})
	release, err := quota.CheckBeforeWrite(target.user.ID, target.user.Fs, target.user.QuotaBytes, size)
	if err != nil {
		return errToStatus(err), err
	}
	defer release()
	// Every file replaced becomes an old version first, one by one: a folder
	// merged into an existing one replaces what is inside it.
	archive := func(p string) error {
		return syncService.ArchiveBeforeWrite(target.user.ID, target.scopePath(p), false)
	}
	d.touched = append(d.touched, target.at(dst))
	err = copyAcross(d.user.Fs, src, target.user.Fs, dst, d.settings.FileMode, d.settings.DirMode, archive)
	if former := undoCopyAtFormerPath(target, syncService, dst); former != nil {
		return errToStatus(former), former
	}
	if err != nil {
		return errToStatus(err), err
	}
	quota.Invalidate(target.user.ID)
	if action == "rename" {
		if err := keepVersionsLeftBehind(d, syncService, src); err != nil {
			return errToStatus(err), err
		}
		if err := d.user.Fs.RemoveAll(src); err != nil {
			return errToStatus(err), err
		}
		// Shared with people from where it was: those shares do not follow
		// it to someone else's files.
		_ = d.store.Grants.DeleteUnder(d.user.ID, d.scopePath(src))
		quota.Invalidate(d.user.ID)
	}
	return http.StatusOK, nil
}
