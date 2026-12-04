package sync

import (
	"encoding/json"
	"strings"

	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
)

// ServerStorageUnavailable stands in for the server Syncthing's "no space"
// errors in everything a user sees. Its own text ("insufficient space in
// folder … (/srv/users/ana/fotos): current 0 B < required 1.0 MB") tells
// any user how full the server's disk is and where it keeps their files;
// a user only needs to know that the server could not write, and that it
// is not their quota. The clients turn this into a sentence.
const ServerStorageUnavailable = "server storage unavailable"

// PublicSyncError is raw, a per-file or folder error from the server's
// Syncthing, as a user may see it: a full disk becomes
// ServerStorageUnavailable, and the folder's absolute path on the server
// is cut from any other message, leaving paths relative to the folder.
func PublicSyncError(raw, folderAbs string) string {
	r := strings.ToLower(raw)
	if strings.Contains(r, "no space left") || strings.Contains(r, "insufficient space") {
		return ServerStorageUnavailable
	}
	if folderAbs != "" && folderAbs != "/" {
		raw = strings.ReplaceAll(raw, folderAbs, "")
	}
	return raw
}

// PublicEvent is ev with every error text in its payload passed through
// PublicSyncError — ItemFinished and StateChanged carry "error", and
// FolderErrors a list of {"path", "error"}. Anything that does not parse
// is left as it was: the events feed never fails over a payload.
func PublicEvent(ev syncthingmgr.Event, folderAbs string) syncthingmgr.Event {
	if len(ev.Data) == 0 || !strings.Contains(string(ev.Data), `"error`) {
		return ev
	}
	var data map[string]any
	if err := json.Unmarshal(ev.Data, &data); err != nil {
		return ev
	}
	if s, ok := data["error"].(string); ok {
		data["error"] = PublicSyncError(s, folderAbs)
	}
	if list, ok := data["errors"].([]any); ok {
		for _, item := range list {
			if m, ok := item.(map[string]any); ok {
				if s, ok := m["error"].(string); ok {
					m["error"] = PublicSyncError(s, folderAbs)
				}
			}
		}
	}
	out, err := json.Marshal(data)
	if err != nil {
		return ev
	}
	ev.Data = out
	return ev
}

// FolderRoots maps each of the owner's folders (by Syncthing folder ID) to
// its absolute path on the server, for PublicSyncError. A folder whose
// path cannot be resolved maps to "" (its messages are then only cleaned
// of a full disk).
func (s *Service) FolderRoots(ownerUserID uint) (map[string]string, error) {
	folders, err := s.ListFolders(ownerUserID)
	if err != nil {
		return nil, err
	}
	roots := make(map[string]string, len(folders))
	for _, f := range folders {
		abs, err := s.resolveScopedPath(ownerUserID, f.PathRelative)
		if err != nil {
			abs = ""
		}
		roots[f.STFolderID] = abs
	}
	return roots, nil
}
