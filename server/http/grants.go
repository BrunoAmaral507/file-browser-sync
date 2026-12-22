package fbhttp

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	gopath "path"
	"sort"
	"strconv"
	"strings"

	"github.com/gorilla/mux"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/files"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/sharing"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

// "Compartilhar com…" (grants): an item shared with a user or a group is
// reached at /api/shared/{grantId}/{resources|raw|preview|tus|search|size|
// subtitle}/… with the recipient's own login. withUser sees the grant in
// the request context (sharedRoute) and switches the request to the
// OWNER, rebased on the shared item — the same move the public links make
// (withHashFile) — with the permissions cut to the grant's mode. So every
// file handler works unchanged, and quota, versions, Lixeira, rules and
// hooks are the owner's, as they must be.

type grantCtxKey struct{}

// sharedRoute strips "/api/shared/{grant}/{kind}" and marks the request
// with the grant, then hands it to the regular handler.
func sharedRoute(kind string, fn handleFunc, store *storage.Storage, server *settings.Server) http.Handler {
	inner := handle(fn, "", store, server)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		id, err := strconv.ParseUint(mux.Vars(r)["grant"], 10, 0)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		prefix := "/api/shared/" + mux.Vars(r)["grant"] + "/" + kind
		r2 := r.Clone(context.WithValue(r.Context(), grantCtxKey{}, uint(id)))
		r2.URL.Path = strings.TrimPrefix(r.URL.Path, prefix)
		if r.URL.RawPath != "" {
			r2.URL.RawPath = strings.TrimPrefix(r.URL.RawPath, prefix)
		}
		inner.ServeHTTP(w, r2)
	})
}

func grantFromContext(r *http.Request) (uint, bool) {
	id, ok := r.Context().Value(grantCtxKey{}).(uint)
	return id, ok
}

// recipientGrant loads grant id if d.user may use it (shared with them
// directly or with a group they are in). Read on every request: revoking
// or leaving the group takes effect at once.
func recipientGrant(d *data, id uint) (*grants.Grant, error) {
	g, err := d.store.Grants.Get(id)
	if err != nil {
		return nil, err
	}
	switch {
	case g.GranteeUserID != 0 && g.GranteeUserID == d.user.ID:
		return g, nil
	case g.GranteeGroupID != 0:
		group, err := d.store.Groups.Get(g.GranteeGroupID)
		if err == nil && group.HasMember(d.user.ID) {
			return g, nil
		}
	}
	return nil, fberrors.ErrNotExist
}

// applyGrant switches d to the owner of grant id, rebased on the shared
// item. Called by withUser for /api/shared/… requests.
func applyGrant(d *data, id uint) (int, error) {
	g, err := recipientGrant(d, id)
	if err != nil {
		// Unknown and not-yours look the same.
		return http.StatusNotFound, nil
	}
	owner, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, g.OwnerUserID)
	if err != nil {
		return http.StatusNotFound, nil
	}
	if !owner.Perm.Share || !owner.Perm.Download {
		// The owner may no longer share: nothing of theirs is reachable.
		return http.StatusNotFound, nil
	}
	d.actor = d.user
	d.grant = g

	perm := owner.Perm
	perm.Admin, perm.Share, perm.Execute = false, false, false
	if g.Mode != grants.ModeWrite {
		perm.Create, perm.Modify, perm.Delete, perm.Rename = false, false, false, false
	}
	base := g.Path
	if !g.IsDir {
		// A single file: rooted at its folder, only its own name visible;
		// it can be edited (write) but not deleted, renamed or joined by
		// new files.
		base = gopath.Dir(g.Path)
		d.onlyName = gopath.Base(g.Path)
		perm.Create, perm.Delete, perm.Rename = false, false, false
	}
	owner.Perm = perm
	owner.Fs = files.NewFs(owner.Fs, base, d.server.FollowExternalSymlinks)
	d.user = owner
	d.checkerPrefix = base
	if base == "/" {
		d.checkerPrefix = ""
	}
	return 0, nil
}

// scopePath turns a request path (relative to the possibly rebased Fs)
// back into the owner's scope — what the quota, versions and Lixeira
// calls expect. Unchanged for a user's own requests.
func (d *data) scopePath(p string) string {
	if d.checkerPrefix == "" {
		return p
	}
	return gopath.Join(d.checkerPrefix, p)
}

// grantResponse is a grant as its owner sees it (who has access).
type grantResponse struct {
	ID    uint     `json:"id"`
	Path  string   `json:"path"`
	IsDir bool     `json:"isDir"`
	Mode  string   `json:"mode"`
	User  *userRef `json:"user,omitempty"`
	Group *struct {
		ID   uint   `json:"id"`
		Name string `json:"name"`
	} `json:"group,omitempty"`
}

func toGrantResponse(d *data, g *grants.Grant, names map[uint]string) grantResponse {
	res := grantResponse{ID: g.ID, Path: g.Path, IsDir: g.IsDir, Mode: g.Mode}
	if g.GranteeUserID != 0 {
		res.User = &userRef{ID: g.GranteeUserID, Username: names[g.GranteeUserID]}
	}
	if g.GranteeGroupID != 0 {
		name := ""
		if group, err := d.store.Groups.Get(g.GranteeGroupID); err == nil {
			name = group.Name
		}
		res.Group = &struct {
			ID   uint   `json:"id"`
			Name string `json:"name"`
		}{g.GranteeGroupID, name}
	}
	return res
}

// grantsListHandler: GET /api/grants (everything I shared) or
// ?path=/x (who has access to that item) or ?dir=/x (which names in that
// folder are shared — for the "Compartilhada" tag).
var grantsListHandler = withPermShare(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	mine, err := d.store.Grants.ByOwner(d.user.ID)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	q := r.URL.Query()
	if dir := q.Get("dir"); dir != "" {
		dir = grants.CleanPath(dir)
		names := map[string]bool{}
		for _, g := range mine {
			if gopath.Dir(g.Path) == dir {
				names[gopath.Base(g.Path)] = true
			}
		}
		out := []string{}
		for n := range names {
			out = append(out, n)
		}
		sort.Strings(out)
		return renderJSON(w, r, out)
	}
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	only := q.Get("path")
	res := []grantResponse{}
	for _, g := range mine {
		if only != "" && g.Path != grants.CleanPath(only) {
			continue
		}
		res = append(res, toGrantResponse(d, g, names))
	}
	sort.Slice(res, func(i, j int) bool {
		if res[i].Path != res[j].Path {
			return res[i].Path < res[j].Path
		}
		return res[i].ID < res[j].ID
	})
	return renderJSON(w, r, res)
})

type grantRequest struct {
	Path    string `json:"path"`
	UserID  uint   `json:"userId"`
	GroupID uint   `json:"groupId"`
	Mode    string `json:"mode"`
}

// grantCreateHandler: POST /api/grants {path, userId|groupId, mode} — an
// item of mine with a user or a group I created or am in. Sharing it again
// with the same one changes the mode.
var grantCreateHandler = withPermShare(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	if r.Body == nil {
		return http.StatusBadRequest, fberrors.ErrEmptyRequest
	}
	var req grantRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		return http.StatusBadRequest, err
	}
	p := grants.CleanPath(req.Path)
	if p == "/" || !d.Check(p) {
		return http.StatusForbidden, nil
	}
	info, err := d.user.Fs.Stat(p)
	if err != nil {
		return errToStatus(err), err
	}
	if req.UserID != 0 {
		if _, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, req.UserID); err != nil {
			return http.StatusBadRequest, fberrors.ErrInvalidRequestParams
		}
	}
	if req.GroupID != 0 {
		group, err := d.store.Groups.Get(req.GroupID)
		if err != nil || (group.OwnerUserID != d.user.ID && !group.HasMember(d.user.ID)) {
			return http.StatusBadRequest, fberrors.ErrInvalidRequestParams
		}
	}
	g := &grants.Grant{
		OwnerUserID: d.user.ID, Path: p, IsDir: info.IsDir(),
		GranteeUserID: req.UserID, GranteeGroupID: req.GroupID, Mode: req.Mode,
	}
	if err := d.store.Grants.Save(g); err != nil {
		if errors.Is(err, grants.ErrInvalid) {
			return http.StatusBadRequest, err
		}
		return http.StatusInternalServerError, err
	}
	kickSharing()
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	return renderJSON(w, r, toGrantResponse(d, g, names))
})

func ownGrant(r *http.Request, d *data) (*grants.Grant, int, error) {
	id, err := strconv.ParseUint(mux.Vars(r)["id"], 10, 0)
	if err != nil {
		return nil, http.StatusBadRequest, err
	}
	g, err := d.store.Grants.Get(uint(id))
	if err != nil || g.OwnerUserID != d.user.ID {
		return nil, http.StatusNotFound, fberrors.ErrNotExist
	}
	return g, 0, nil
}

// grantUpdateHandler: PUT /api/grants/{id} {mode}.
var grantUpdateHandler = withPermShare(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	g, status, err := ownGrant(r, d)
	if err != nil {
		return status, err
	}
	var req grantRequest
	if r.Body == nil || json.NewDecoder(r.Body).Decode(&req) != nil {
		return http.StatusBadRequest, fberrors.ErrEmptyRequest
	}
	g.Mode = req.Mode
	if err := d.store.Grants.Save(g); err != nil {
		return http.StatusBadRequest, err
	}
	kickSharing()
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	return renderJSON(w, r, toGrantResponse(d, g, names))
})

// grantDeleteHandler: DELETE /api/grants/{id} — stop sharing; the
// recipient loses access at once. Any user may delete their own grants,
// even after losing the share permission.
var grantDeleteHandler = withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
	g, status, err := ownGrant(r, d)
	if err != nil {
		return status, err
	}
	if err := d.store.Grants.Delete(g.ID); err != nil {
		return http.StatusInternalServerError, err
	}
	kickSharing()
	return http.StatusNoContent, nil
})

// sharedItem is one entry of "Compartilhado comigo".
type sharedItem struct {
	ID    uint    `json:"id"`
	Name  string  `json:"name"`
	IsDir bool    `json:"isDir"`
	Mode  string  `json:"mode"`
	Owner userRef `json:"owner"`
	// Via: the group it came through, when not shared with me directly.
	Via string `json:"via,omitempty"`
}

// sharedListHandler: GET /api/shared — what others shared with me
// (directly or through my groups). Never the owner's real path.
var sharedListHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	groupIDs, err := d.store.Groups.IDsWithMember(d.user.ID)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	list, err := d.store.Grants.ForRecipient(d.user.ID, groupIDs)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	res := []sharedItem{}
	for _, g := range list {
		owner, err := d.store.Users.Get(d.server.Root, d.server.FollowExternalSymlinks, g.OwnerUserID)
		if err != nil || !owner.Perm.Share || !owner.Perm.Download {
			continue
		}
		item := sharedItem{
			ID: g.ID, Name: g.Name(), IsDir: g.IsDir, Mode: g.Mode,
			Owner: userRef{ID: g.OwnerUserID, Username: names[g.OwnerUserID]},
		}
		if g.GranteeGroupID != 0 {
			if group, err := d.store.Groups.Get(g.GranteeGroupID); err == nil {
				item.Via = group.Name
			}
		}
		res = append(res, item)
	}
	sort.Slice(res, func(i, j int) bool {
		return strings.ToLower(res[i].Name) < strings.ToLower(res[j].Name)
	})
	return renderJSON(w, r, res)
})

// sharedInfoHandler: GET /api/shared/{grant} — one entry plus what the
// recipient may do there (the web hides the rest).
var sharedInfoHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	id, err := strconv.ParseUint(mux.Vars(r)["grant"], 10, 0)
	if err != nil {
		return http.StatusBadRequest, err
	}
	g, err := recipientGrant(d, uint(id))
	if err != nil {
		return http.StatusNotFound, nil
	}
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	return renderJSON(w, r, sharedItem{
		ID: g.ID, Name: g.Name(), IsDir: g.IsDir, Mode: g.Mode,
		Owner: userRef{ID: g.OwnerUserID, Username: names[g.OwnerUserID]},
	})
})

// sharedLeaveHandler: DELETE /api/shared/{grant} — the person it was
// shared with takes it out of their files. Only a share made to them
// directly; one that came through a group goes by leaving the group (409).
var sharedLeaveHandler = withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
	id, err := strconv.ParseUint(mux.Vars(r)["grant"], 10, 0)
	if err != nil {
		return http.StatusBadRequest, err
	}
	g, err := recipientGrant(d, uint(id))
	if err != nil {
		return http.StatusNotFound, nil
	}
	if g.GranteeUserID != d.user.ID {
		return http.StatusConflict, nil
	}
	if err := d.store.Grants.Delete(g.ID); err != nil {
		return http.StatusInternalServerError, err
	}
	kickSharing()
	return http.StatusNoContent, nil
})

// sharingMgr syncs folders shared with people to their devices (set by
// SetSharing at startup; nil = no sync engine: nothing to sync).
var sharingMgr *sharing.Manager

// SetSharing hands the running sharing manager to the API.
func SetSharing(m *sharing.Manager) { sharingMgr = m }

// kickSharing: a grant or a group changed, so the folders shared with
// people have to reach (or stop reaching) their devices. The cached mount
// lists need nothing here — they key off the grant/group change counters
// (see mountsFor).
func kickSharing() { sharingMgr.Kick() }

// mayStartSync checks what the web would before syncing rest of a share: it
// is there, and no rule of its owner hides part of it.
func mayStartSync(d *data, grantID uint, rest string) (int, error) {
	owner := *d
	if status, err := applyGrant(&owner, grantID); status != 0 {
		return status, err
	}
	p := slashClean(rest)
	info, err := owner.user.Fs.Stat(p)
	if err != nil {
		return errToStatus(err), err
	}
	if !info.IsDir() || owner.onlyName != "" {
		return http.StatusBadRequest, sharing.ErrNotAFolder
	}
	if !owner.CheckRules(p) {
		return http.StatusForbidden, nil
	}
	if err := checkDescendants(&owner, p, ""); err != nil {
		return errToStatus(err), err
	}
	return 0, nil
}

// sharedSyncHandler: POST /api/shared/{grant}/sync — "Sincronizar" on a
// folder shared with me: it becomes (or already is) a synced folder of its
// owner's, shared with my devices. Returns it as the folder list does.
var sharedSyncHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	if sharingMgr == nil {
		return http.StatusServiceUnavailable, errors.New("sync engine not configured")
	}
	id, err := strconv.ParseUint(mux.Vars(r)["grant"], 10, 0)
	if err != nil {
		return http.StatusBadRequest, err
	}
	if status, err := mayStartSync(d, uint(id), ""); status != 0 {
		return status, err
	}
	a, err := sharingMgr.StartSync(r.Context(), d.user.ID, uint(id), "")
	switch {
	case errors.Is(err, sharing.ErrNested), errors.Is(err, fbsync.ErrFolderOverlap):
		return http.StatusConflict, err
	case errors.Is(err, sharing.ErrNotAFolder):
		return http.StatusBadRequest, err
	case errors.Is(err, fberrors.ErrNotExist):
		return http.StatusNotFound, nil
	case err != nil:
		return errToStatus(err), err
	}
	return renderJSON(w, r, sharedFolderResponse(d, a, mountsFor(d)))
})

// sharedFolderResponse is a folder someone shared with me as my apps see
// it: its path is where it is in MY files ("Viagem 2026/fotos" — the
// mount), with how and by whom.
func sharedFolderResponse(d *data, a *sharing.Access, mounts []mount) folderResponse {
	name := a.Grant.Name()
	for _, m := range mounts {
		if m.Grant.ID == a.Grant.ID {
			name = m.Name
		}
	}
	names, _ := userNames(d)
	return folderResponse{
		SyncFolder: redactFolder(a.Folder), Path: strings.TrimPrefix(name+a.Rest, "/"), Access: a.Mode,
		OwnerName: names[a.Folder.OwnerUserID], GrantID: a.Grant.ID,
	}
}
