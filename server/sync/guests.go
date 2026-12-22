package sync

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"path"
	"path/filepath"
	"sort"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
)

// Folders shared with other users ("Compartilhar com pessoas" + sync): the
// folder stays its owner's (quota, versions, Lixeira, retention), and the
// server's Syncthing shares it with the devices of every user who has
// access — its guests — besides the owner's. Who those users are is decided
// outside this package (server/sharing, from grants and groups); this
// file only does what needs the Syncthing sidecar and the folder records.

// AllFolders lists every user's folders.
func (s *Service) AllFolders() ([]*SyncFolder, error) {
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return nil, err
	}
	all := []*SyncFolder{}
	for _, o := range owners {
		mine, err := s.storage.ForUser(o.ID).ListFolders()
		if err != nil {
			return nil, err
		}
		all = append(all, mine...)
	}
	return all, nil
}

// FolderByID finds a folder whoever owns it — for an access already
// checked by the caller (a guest's request).
func (s *Service) FolderByID(id string) (*SyncFolder, error) {
	all, err := s.AllFolders()
	if err != nil {
		return nil, err
	}
	for _, f := range all {
		if f.ID == id {
			return f, nil
		}
	}
	return nil, fberrors.ErrNotExist
}

// CleanFolderPath is the form folder paths are compared in ("/a/b").
func CleanFolderPath(p string) string {
	return path.Clean("/" + filepath.ToSlash(p))
}

// FolderAt is the owner's folder rooted exactly at pathRelative, if any.
func (s *Service) FolderAt(ownerUserID uint, pathRelative string) (*SyncFolder, error) {
	folders, err := s.ListFolders(ownerUserID)
	if err != nil {
		return nil, err
	}
	want := CleanFolderPath(pathRelative)
	for _, f := range folders {
		if CleanFolderPath(f.PathRelative) == want {
			return f, nil
		}
	}
	return nil, nil
}

// OverlappingFolder is an owner's folder that contains pathRelative or
// sits inside it (but is not exactly it) — Syncthing cannot sync a folder
// inside another.
func (s *Service) OverlappingFolder(ownerUserID uint, pathRelative string) (*SyncFolder, error) {
	folders, err := s.ListFolders(ownerUserID)
	if err != nil {
		return nil, err
	}
	want := CleanFolderPath(pathRelative)
	for _, f := range folders {
		have := CleanFolderPath(f.PathRelative)
		if have == want {
			continue
		}
		if have == "/" || want == "/" ||
			len(want) > len(have) && want[:len(have)+1] == have+"/" ||
			len(have) > len(want) && have[:len(want)+1] == want+"/" {
			return f, nil
		}
	}
	return nil, nil
}

// FolderRoot is the folder's absolute path on the server (for cleaning it
// out of messages sent to a guest).
func (s *Service) FolderRoot(f *SyncFolder) string {
	abs, err := s.resolveScopedPath(f.OwnerUserID, f.PathRelative)
	if err != nil {
		return ""
	}
	return abs
}

// DeviceMap is every user's paired devices, by user ID — read once and
// handed to SetFolderGuests for each folder. Reading it per folder meant
// one full user list plus one device query per user, per folder, on a loop
// that runs every minute: with U users and F folders, U×F database reads a
// minute for a list that rarely changes.
type DeviceMap map[uint][]string

// DevicesByUser reads every user's device IDs in one pass.
func (s *Service) DevicesByUser() (DeviceMap, error) {
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return nil, err
	}
	out := make(DeviceMap, len(owners))
	for _, o := range owners {
		devices, err := s.storage.ForUser(o.ID).ListDevices()
		if err != nil {
			return nil, err
		}
		ids := make([]string, 0, len(devices))
		for _, d := range devices {
			ids = append(ids, d.STDeviceID)
		}
		out[o.ID] = ids
	}
	return out, nil
}

// SetFolderGuests makes the server's Syncthing share folder f with the
// owner's devices plus every device of guests (user ID → may they edit),
// and with no other user's device. What a guest who may only view changes
// on their side is refused by the server's Syncthing itself, whatever
// client they use. Devices that belong to no user (the server itself) are
// left as they are. byUser comes from DevicesByUser; nil reads it here,
// for a caller doing a single folder.
func (s *Service) SetFolderGuests(ctx context.Context, f *SyncFolder, guests map[uint]bool, byUser DeviceMap) error {
	if byUser == nil {
		var err error
		if byUser, err = s.DevicesByUser(); err != nil {
			return err
		}
	}
	want, known := map[string]bool{}, map[string]bool{} // want: device → may edit
	for userID, devices := range byUser {
		for _, id := range devices {
			known[id] = true
			mayEdit, isGuest := guests[userID]
			if isOwner := userID == f.OwnerUserID; isOwner || isGuest {
				want[id] = want[id] || isOwner || mayEdit
			}
		}
	}
	changed, err := s.st.setFolderDevices(ctx, f.STFolderID, want, known)
	if err != nil {
		return err
	}
	if changed {
		// How many people (besides the owner) now sync it; never IDs, which
		// read as noise in Atividade.
		s.audit(f.OwnerUserID, AuditFolderGuests, folderTarget(f), fmt.Sprintf("people=%d", len(guests)))
	}
	return nil
}

// setFolderDevices brings a folder's device list to: every device in want
// (read-only where false),
// none of the other known (user) devices, and whatever unknown device was
// there (the server's own). Reports whether anything changed.
func (a *stAPI) setFolderDevices(ctx context.Context, stFolderID string, want, known map[string]bool) (bool, error) {
	mu := a.lockFolder(stFolderID)
	mu.Lock()
	defer mu.Unlock()

	client, baseURL := a.engine.Client()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/rest/config/folders/"+stFolderID, nil)
	if err != nil {
		return false, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return false, fmt.Errorf("syncthing api GET folder %s: %w", stFolderID, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return false, fmt.Errorf("syncthing api GET folder %s: status %d", stFolderID, resp.StatusCode)
	}
	var folder stFolder
	if err := json.NewDecoder(resp.Body).Decode(&folder); err != nil {
		return false, fmt.Errorf("decoding folder %s: %w", stFolderID, err)
	}

	devices := []stFolderDevice{}
	have := map[string]bool{}
	changed := false
	for _, d := range folder.Devices {
		if mayEdit, wanted := want[d.DeviceID]; wanted && d.ReadOnly == mayEdit {
			d.ReadOnly = !mayEdit
			changed = true
		} else if known[d.DeviceID] && !wanted {
			changed = true
			continue
		}
		have[d.DeviceID] = true
		devices = append(devices, d)
	}
	ids := make([]string, 0, len(want))
	for id := range want {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for _, id := range ids {
		if !have[id] {
			devices = append(devices, stFolderDevice{DeviceID: id, ReadOnly: !want[id]})
			changed = true
		}
	}
	if !changed {
		return false, nil
	}
	// PATCH, never PUT: see shareFolderWithDevice.
	return true, a.do(ctx, http.MethodPatch, "/rest/config/folders/"+stFolderID, map[string]any{"devices": devices})
}
