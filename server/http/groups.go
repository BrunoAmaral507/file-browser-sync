package fbhttp

import (
	"encoding/json"
	"errors"
	"net/http"
	"sort"
	"strconv"
	"strings"

	"github.com/gorilla/mux"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/groups"
)

// userRef is how another user is shown to someone sharing: id and name
// only — never scope, quota or permissions.
type userRef struct {
	ID       uint   `json:"id"`
	Username string `json:"username"`
}

type groupResponse struct {
	ID      uint      `json:"id"`
	Name    string    `json:"name"`
	Owner   userRef   `json:"owner"`
	Members []userRef `json:"members"`
	// Role of the person asking: "owner" (created it; may change it) or
	// "member".
	Role string `json:"role"`
}

type groupRequest struct {
	Name    string `json:"name"`
	Members []uint `json:"members"`
	// OwnerID: an admin creating a group for someone, or handing it over.
	OwnerID uint `json:"ownerId"`
}

// canCreateGroups: the "Criar grupos" permission (an admin always may).
func canCreateGroups(d *data) bool {
	return d.user.Perm.Admin || d.user.Perm.CreateGroups
}

// mayPickPeople: sharing or making groups needs the user directory.
func mayPickPeople(d *data) bool {
	return d.user.Perm.Admin || d.user.Perm.CreateGroups ||
		(d.user.Perm.Share && d.user.Perm.Download)
}

// userNames maps every user ID to its name (one read for a whole list).
func userNames(d *data) (map[uint]string, error) {
	all, err := d.store.Users.Gets(d.server.Root, d.server.FollowExternalSymlinks)
	if err != nil {
		return nil, err
	}
	names := make(map[uint]string, len(all))
	for _, u := range all {
		names[u.ID] = u.Username
	}
	return names, nil
}

func toGroupResponse(g *groups.Group, names map[uint]string, viewer uint) groupResponse {
	res := groupResponse{
		ID:      g.ID,
		Name:    g.Name,
		Owner:   userRef{ID: g.OwnerUserID, Username: names[g.OwnerUserID]},
		Members: []userRef{},
		Role:    "member",
	}
	if g.OwnerUserID == viewer {
		res.Role = "owner"
	}
	for _, m := range g.Members {
		if name, ok := names[m]; ok {
			res.Members = append(res.Members, userRef{ID: m, Username: name})
		}
	}
	sort.Slice(res.Members, func(i, j int) bool {
		return strings.ToLower(res.Members[i].Username) < strings.ToLower(res.Members[j].Username)
	})
	return res
}

func groupStatus(err error) int {
	switch {
	case errors.Is(err, groups.ErrNameTaken):
		return http.StatusConflict
	case errors.Is(err, groups.ErrBadName):
		return http.StatusBadRequest
	default:
		return errToStatus(err)
	}
}

// loadGroup reads the {id} group; only its owner, its members and an admin
// may see it.
func loadGroup(r *http.Request, d *data) (*groups.Group, int, error) {
	id, err := strconv.ParseUint(mux.Vars(r)["id"], 10, 0)
	if err != nil {
		return nil, http.StatusBadRequest, err
	}
	g, err := d.store.Groups.Get(uint(id))
	if err != nil {
		return nil, errToStatus(err), err
	}
	if g.OwnerUserID != d.user.ID && !g.HasMember(d.user.ID) && !d.user.Perm.Admin {
		return nil, http.StatusNotFound, fberrors.ErrNotExist
	}
	return g, 0, nil
}

func decodeGroupRequest(r *http.Request, d *data) (*groupRequest, int, error) {
	if r.Body == nil {
		return nil, http.StatusBadRequest, fberrors.ErrEmptyRequest
	}
	var req groupRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		return nil, http.StatusBadRequest, err
	}
	names, err := userNames(d)
	if err != nil {
		return nil, http.StatusInternalServerError, err
	}
	for _, m := range req.Members {
		if _, ok := names[m]; !ok {
			return nil, http.StatusBadRequest, fberrors.ErrInvalidRequestParams
		}
	}
	if req.OwnerID != 0 {
		if !d.user.Perm.Admin {
			return nil, http.StatusForbidden, nil
		}
		if _, ok := names[req.OwnerID]; !ok {
			return nil, http.StatusBadRequest, fberrors.ErrInvalidRequestParams
		}
	}
	return &req, 0, nil
}

// groupsListHandler: GET /api/groups — the groups I created and the ones
// I am in (an admin sees all with ?all=1). Any user: someone without the
// share permission can still be a member, see it and leave.
var groupsListHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	var (
		list []*groups.Group
		err  error
	)
	if d.user.Perm.Admin && r.URL.Query().Get("all") == "1" {
		list, err = d.store.Groups.All()
	} else {
		list, err = d.store.Groups.ForUser(d.user.ID)
	}
	if err != nil {
		return http.StatusInternalServerError, err
	}
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	res := make([]groupResponse, 0, len(list))
	for _, g := range list {
		res = append(res, toGroupResponse(g, names, d.user.ID))
	}
	sort.Slice(res, func(i, j int) bool {
		if res[i].Role != res[j].Role {
			return res[i].Role == "owner"
		}
		return strings.ToLower(res[i].Name) < strings.ToLower(res[j].Name)
	})
	return renderJSON(w, r, res)
})

// groupCreateHandler: POST /api/groups {name, members} — the new group
// belongs to whoever creates it (an admin may name another owner). Needs
// the "Criar grupos" permission.
var groupCreateHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	if !canCreateGroups(d) {
		return http.StatusForbidden, nil
	}
	req, status, err := decodeGroupRequest(r, d)
	if status != 0 || err != nil {
		return status, err
	}
	owner := d.user.ID
	if req.OwnerID != 0 {
		owner = req.OwnerID
	}
	g := &groups.Group{OwnerUserID: owner, Name: req.Name, Members: req.Members}
	if err := d.store.Groups.Save(g); err != nil {
		return groupStatus(err), err
	}
	kickSharing()
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	// 200, not 201: the web's fetchJSON only reads a 200 as success.
	return renderJSON(w, r, toGroupResponse(g, names, d.user.ID))
})

var groupGetHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	g, status, err := loadGroup(r, d)
	if err != nil {
		return status, err
	}
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	return renderJSON(w, r, toGroupResponse(g, names, d.user.ID))
})

// groupUpdateHandler: PUT /api/groups/{id} {name, members, ownerId} — the
// group's owner (or an admin) only; only an admin hands it to another
// owner.
var groupUpdateHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	g, status, err := loadGroup(r, d)
	if err != nil {
		return status, err
	}
	if g.OwnerUserID != d.user.ID && !d.user.Perm.Admin {
		return http.StatusForbidden, nil
	}
	req, status, err := decodeGroupRequest(r, d)
	if status != 0 || err != nil {
		return status, err
	}
	g.Name, g.Members = req.Name, req.Members
	if req.OwnerID != 0 {
		g.OwnerUserID = req.OwnerID
	}
	if err := d.store.Groups.Save(g); err != nil {
		return groupStatus(err), err
	}
	kickSharing()
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	return renderJSON(w, r, toGroupResponse(g, names, d.user.ID))
})

var groupDeleteHandler = withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
	g, status, err := loadGroup(r, d)
	if err != nil {
		return status, err
	}
	if g.OwnerUserID != d.user.ID && !d.user.Perm.Admin {
		return http.StatusForbidden, nil
	}
	if err := d.store.Groups.Delete(g.ID); err != nil {
		return http.StatusInternalServerError, err
	}
	// What was shared with the group stops being reachable.
	_ = d.store.Grants.ForgetGroup(g.ID)
	kickSharing()
	return http.StatusNoContent, nil
})

// groupLeaveHandler: POST /api/groups/{id}/leave — a member takes
// themselves out (any user, even without the share permission).
var groupLeaveHandler = withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
	g, status, err := loadGroup(r, d)
	if err != nil {
		return status, err
	}
	if !g.HasMember(d.user.ID) {
		return http.StatusBadRequest, fberrors.ErrInvalidRequestParams
	}
	members := g.Members[:0]
	for _, m := range g.Members {
		if m != d.user.ID {
			members = append(members, m)
		}
	}
	g.Members = members
	if err := d.store.Groups.Save(g); err != nil {
		return http.StatusInternalServerError, err
	}
	kickSharing()
	return http.StatusNoContent, nil
})

// directoryHandler: GET /api/directory?q= — other users by name (id and
// name only), to add to a group or share with. At most 20.
var directoryHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	if !mayPickPeople(d) {
		return http.StatusForbidden, nil
	}
	q := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("q")))
	all, err := d.store.Users.Gets(d.server.Root, d.server.FollowExternalSymlinks)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	res := []userRef{}
	for _, u := range all {
		if u.ID == d.user.ID || !strings.Contains(strings.ToLower(u.Username), q) {
			continue
		}
		res = append(res, userRef{ID: u.ID, Username: u.Username})
	}
	sort.Slice(res, func(i, j int) bool {
		return strings.ToLower(res[i].Username) < strings.ToLower(res[j].Username)
	})
	if len(res) > 20 {
		res = res[:20]
	}
	return renderJSON(w, r, res)
})

// forgetUserEverywhere runs after a user is deleted: their groups go and
// they leave the others. Best-effort: the user is already gone.
func forgetUserEverywhere(d *data, userID uint) {
	deleted, _ := d.store.Groups.ForgetUser(userID)
	for _, id := range deleted {
		_ = d.store.Grants.ForgetGroup(id)
	}
	_ = d.store.Grants.ForgetUser(userID)
	kickSharing()
}

// groupGrant is something shared with a group, as its owner or an admin
// sees it.
type groupGrant struct {
	ID    uint    `json:"id"`
	Name  string  `json:"name"`
	Path  string  `json:"path"`
	IsDir bool    `json:"isDir"`
	Mode  string  `json:"mode"`
	Owner userRef `json:"owner"`
}

// groupGrantsHandler: GET /api/groups/{id}/grants — what is shared with
// the group (the group's owner or an admin).
var groupGrantsHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	g, status, err := loadGroup(r, d)
	if err != nil {
		return status, err
	}
	if g.OwnerUserID != d.user.ID && !d.user.Perm.Admin {
		return http.StatusForbidden, nil
	}
	names, err := userNames(d)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	all, err := d.store.Grants.ForGroup(g.ID)
	if err != nil {
		return http.StatusInternalServerError, err
	}
	res := []groupGrant{}
	for _, gr := range all {
		res = append(res, groupGrant{
			ID: gr.ID, Name: gr.Name(), Path: gr.Path, IsDir: gr.IsDir, Mode: gr.Mode,
			Owner: userRef{ID: gr.OwnerUserID, Username: names[gr.OwnerUserID]},
		})
	}
	sort.Slice(res, func(i, j int) bool { return strings.ToLower(res[i].Name) < strings.ToLower(res[j].Name) })
	return renderJSON(w, r, res)
})
