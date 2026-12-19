package sync

import (
	"context"
	"time"
)

// WatchContentChanges calls changed with the disk path of every synced
// folder whose content Syncthing just changed — a device's file arriving,
// the server's watcher seeing an edit — at most once a second per folder.
// The web's folder sizes forget that folder with it. Runs until ctx ends.
func (s *Service) WatchContentChanges(ctx context.Context, changed func(absPath string)) {
	events, unsubscribe := s.events.Subscribe()
	defer unsubscribe()
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	pending := map[string]bool{}
	for {
		select {
		case <-ctx.Done():
			return
		case ev := <-events:
			// Both are in Syncthing's default event mask; LocalIndexUpdated
			// covers scans and finished pulls alike.
			if ev.Type != "LocalIndexUpdated" && ev.Type != "ItemFinished" {
				continue
			}
			if id, ok := ev.FolderID(); ok {
				pending[id] = true
			}
		case <-tick.C:
			if len(pending) == 0 {
				continue
			}
			folders, err := s.AllFolders()
			if err != nil {
				continue // try again next tick, pending kept
			}
			for _, f := range folders {
				if !pending[f.STFolderID] {
					continue
				}
				if abs, err := s.resolveScopedPath(f.OwnerUserID, f.PathRelative); err == nil {
					changed(abs)
				}
			}
			clear(pending)
		}
	}
}
