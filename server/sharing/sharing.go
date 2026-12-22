// Package sharing syncs folders shared with other users ("Compartilhar com
// pessoas", server/grants) to their computers and phones: a folder
// shared with someone, once synced, is shared by the server's Syncthing
// with that person's devices too. The folder stays its owner's (quota,
// versions, Lixeira). Here because it needs grants, groups and sync
// together, which must not import one another.
package sharing

import (
	"context"
	"errors"
	"log"
	"path"
	"sort"
	"strings"
	"sync"
	"time"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/grants"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// ErrNested: the shared folder is inside one of the owner's synced folders
// (or contains one) — Syncthing cannot sync a folder inside another.
var ErrNested = errors.New("sharing: inside another synced folder")

// ErrNotAFolder: only folders sync (a shared single file is web/app only).
var ErrNotAFolder = errors.New("sharing: only folders can be synced")

// Access is a synced folder someone else shared with a user.
type Access struct {
	Folder *fbsync.SyncFolder
	Grant  *grants.Grant
	// Where the folder is inside what was shared ("" = the shared folder
	// itself, "/fotos" = a synced folder inside it).
	Rest string
	// "read" (Pode ver) or "write" (Pode editar) — the stronger of all the
	// grants that reach the user for this folder.
	Mode string
}

type Manager struct {
	store *storage.Storage
	svc   *fbsync.Service
	kick  chan struct{}
	mu    sync.Mutex
}

func New(store *storage.Storage, svc *fbsync.Service) *Manager {
	return &Manager{store: store, svc: svc, kick: make(chan struct{}, 1)}
}

// granteesOf lists the users a grant reaches (the user, or the group's
// members).
func (m *Manager) granteesOf(g *grants.Grant) []uint {
	if !m.mayShare(g.OwnerUserID) {
		return nil
	}
	if g.GranteeUserID != 0 {
		return []uint{g.GranteeUserID}
	}
	group, err := m.store.Groups.Get(g.GranteeGroupID)
	if err != nil {
		return nil
	}
	return group.Members
}

// mayShare: an owner who may no longer share reaches nobody, as on the web
// (applyGrant in server/http/grants.go).
func (m *Manager) mayShare(ownerID uint) bool {
	u, err := m.store.Users.Get("", false, ownerID)
	return err == nil && u.Perm.Share && u.Perm.Download
}

// grantsTo lists the grants that reach userID.
func (m *Manager) grantsTo(userID uint) ([]*grants.Grant, error) {
	groupIDs, err := m.store.Groups.IDsWithMember(userID)
	if err != nil {
		return nil, err
	}
	return m.store.Grants.ForRecipient(userID, groupIDs)
}

// SharedFolders lists the synced folders others shared with userID.
func (m *Manager) SharedFolders(userID uint) ([]Access, error) {
	if m == nil || m.svc == nil {
		return nil, nil
	}
	defer m.svc.ReadPaths()()
	list, err := m.grantsTo(userID)
	if err != nil {
		return nil, err
	}
	byFolder := map[string]*Access{}
	order := []string{}
	for _, g := range list {
		if !g.IsDir || !m.mayShare(g.OwnerUserID) {
			continue
		}
		owned, err := m.svc.ListFolders(g.OwnerUserID)
		if err != nil {
			continue
		}
		root := fbsync.CleanFolderPath(g.Path)
		for _, f := range owned {
			fp := fbsync.CleanFolderPath(f.PathRelative)
			if !under(fp, root) {
				continue
			}
			if a, ok := byFolder[f.ID]; ok {
				if g.Mode == grants.ModeWrite && a.Mode != grants.ModeWrite {
					a.Mode, a.Grant, a.Rest = grants.ModeWrite, g, rest(fp, root)
				}
				continue
			}
			byFolder[f.ID] = &Access{Folder: f, Grant: g, Mode: g.Mode, Rest: rest(fp, root)}
			order = append(order, f.ID)
		}
	}
	out := make([]Access, 0, len(order))
	for _, id := range order {
		out = append(out, *byFolder[id])
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Grant.Name() < out[j].Grant.Name() })
	return out, nil
}

// AccessTo is userID's access to folder id when it is someone else's
// folder shared with them; ErrNotExist otherwise.
func (m *Manager) AccessTo(userID uint, folderID string) (*Access, error) {
	shared, err := m.SharedFolders(userID)
	if err != nil {
		return nil, err
	}
	for _, a := range shared {
		if a.Folder.ID == folderID {
			return &a, nil
		}
	}
	return nil, fberrors.ErrNotExist
}

// under reports whether p is root or inside it.
func under(p, root string) bool {
	return p == root || root == "/" || strings.HasPrefix(p, root+"/")
}

// rest is p relative to root ("" for root itself, "/fotos" below it).
func rest(p, root string) string {
	if p == root {
		return ""
	}
	if root == "/" {
		return p
	}
	return strings.TrimPrefix(p, root)
}

// StartSync is "Sincronizar" on a folder shared with userID — the shared
// folder itself (sub "") or a folder inside it ("/fotos"): the owner's
// folder becomes a synced folder (if it is not one yet) and is shared with
// the devices of everyone with access. The folder is created as the
// owner's.
func (m *Manager) StartSync(ctx context.Context, userID, grantID uint, sub string) (*Access, error) {
	g, err := m.store.Grants.Get(grantID)
	if err != nil {
		return nil, fberrors.ErrNotExist
	}
	reaches := false
	for _, id := range m.granteesOf(g) {
		if id == userID {
			reaches = true
		}
	}
	if !reaches {
		return nil, fberrors.ErrNotExist
	}
	if !g.IsDir {
		return nil, ErrNotAFolder
	}
	target := fbsync.CleanFolderPath(path.Join(g.Path, sub))
	if !under(target, fbsync.CleanFolderPath(g.Path)) {
		return nil, fberrors.ErrNotExist
	}
	m.mu.Lock()
	f, err := m.svc.FolderAt(g.OwnerUserID, target)
	if err == nil && f == nil {
		var other *fbsync.SyncFolder
		other, err = m.svc.OverlappingFolder(g.OwnerUserID, target)
		if err == nil && other != nil {
			err = ErrNested
		}
		if err == nil {
			var owner *users.User
			owner, err = m.store.Users.Get("", false, g.OwnerUserID)
			if err == nil && !fbsync.ModeBidirectional.AllowedFor(owner.Perm) {
				err = fberrors.ErrPermissionDenied
			}
		}
		if err == nil {
			f, err = m.svc.CreateFolder(ctx, g.OwnerUserID, path.Base(target), target,
				fbsync.ModeBidirectional, 0, 0, false)
		}
	}
	m.mu.Unlock()
	if err != nil {
		return nil, err
	}
	if err := m.reconcileFolder(ctx, f, nil, nil); err != nil {
		return nil, err
	}
	return m.AccessTo(userID, f.ID)
}

// guestsOf is who, besides the owner, has access to folder f, and whether
// they may edit (the stronger of their grants).
func (m *Manager) guestsOf(f *fbsync.SyncFolder, all []*grants.Grant) map[uint]bool {
	out := map[uint]bool{}
	want := fbsync.CleanFolderPath(f.PathRelative)
	for _, g := range all {
		// A share of a folder also covers the synced folders inside it.
		if !g.IsDir || g.OwnerUserID != f.OwnerUserID || !under(want, fbsync.CleanFolderPath(g.Path)) {
			continue
		}
		for _, id := range m.granteesOf(g) {
			if id != f.OwnerUserID {
				out[id] = out[id] || g.Mode == grants.ModeWrite
			}
		}
	}
	return out
}

// reconcileFolder brings one folder's device list in line. byOwner and
// byUser are the whole server's grants and devices, read once by
// Reconcile; nil means "read what this one folder needs".
func (m *Manager) reconcileFolder(
	ctx context.Context,
	f *fbsync.SyncFolder,
	byOwner map[uint][]*grants.Grant,
	byUser fbsync.DeviceMap,
) error {
	all, ok := byOwner[f.OwnerUserID]
	if !ok && byOwner == nil {
		var err error
		if all, err = m.store.Grants.ByOwner(f.OwnerUserID); err != nil {
			return err
		}
	}
	return m.svc.SetFolderGuests(ctx, f, m.guestsOf(f, all), byUser)
}

// foldersAndGrants reads both at one moment: with a folder moved in between,
// its guests would match nothing and lose it.
func (m *Manager) foldersAndGrants() ([]*fbsync.SyncFolder, []*grants.Grant, error) {
	defer m.svc.ReadPaths()()
	folders, err := m.svc.AllFolders()
	if err != nil {
		return nil, nil, err
	}
	all, err := m.store.Grants.All()
	return folders, all, err
}

// Reconcile brings every synced folder's device list in line with who has
// access now (grants made or removed, group members in or out, devices
// paired or revoked). Runs every minute, so it reads the grants and the
// devices once for the whole pass rather than once per folder.
func (m *Manager) Reconcile(ctx context.Context) error {
	if m == nil || m.svc == nil {
		return nil
	}
	if err := m.svc.ForgetDeletedUsers(ctx); err != nil {
		log.Printf("sharing: removing deleted users from sync: %v", err)
	}
	folders, all, err := m.foldersAndGrants()
	if err != nil {
		return err
	}
	byOwner := map[uint][]*grants.Grant{}
	for _, g := range all {
		byOwner[g.OwnerUserID] = append(byOwner[g.OwnerUserID], g)
	}
	byUser, err := m.svc.DevicesByUser()
	if err != nil {
		return err
	}
	var errs error
	for _, f := range folders {
		if f.MovingTo != "" {
			continue // its shares may have moved already, and it has not
		}
		errs = errors.Join(errs, m.reconcileFolder(ctx, f, byOwner, byUser))
	}
	return errs
}

// Kick asks for a Reconcile soon (several changes in a row give one).
func (m *Manager) Kick() {
	if m == nil {
		return
	}
	select {
	case m.kick <- struct{}{}:
	default:
	}
}

// Run reconciles on Kick (after a short pause to gather a burst) and every
// interval as a safety net.
func (m *Manager) Run(ctx context.Context, interval time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-m.kick:
			time.Sleep(time.Second)
		case <-ticker.C:
		}
		if err := m.Reconcile(ctx); err != nil {
			log.Printf("sharing: reconciling shared folders: %v", err)
		}
	}
}
