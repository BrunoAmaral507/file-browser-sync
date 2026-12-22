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

// PublicEvent is ev as a user may see it: every error text passed through
// PublicSyncError, and no real Syncthing device ID — of the owner's devices
// or a guest's. A payload that does not parse is dropped, never sent raw.
func PublicEvent(ev syncthingmgr.Event, folderAbs string) syncthingmgr.Event {
	var data any
	err := json.Unmarshal(ev.Data, &data)
	ev.Data = nil
	if err != nil {
		return ev
	}
	cleanEventData(data, folderAbs)
	if out, err := json.Marshal(data); err == nil {
		ev.Data = out
	}
	return ev
}

func cleanEventData(v any, folderAbs string) {
	switch v := v.(type) {
	case map[string]any:
		// "device": FolderCompletion, RemoteIndexUpdated and
		// RemoteDownloadProgress; "modifiedBy" (short ID):
		// Local/RemoteChangeDetected; "remoteSequence" (keyed by device ID):
		// FolderSummary.
		for _, key := range []string{"device", "deviceID", "modifiedBy", "remoteSequence"} {
			delete(v, key)
		}
		for key, item := range v {
			if s, ok := item.(string); ok && (key == "error" || key == "watchError") {
				v[key] = PublicSyncError(s, folderAbs)
			} else {
				cleanEventData(item, folderAbs)
			}
		}
	case []any:
		for _, item := range v {
			cleanEventData(item, folderAbs)
		}
	}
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
