package sync

import (
	"context"
	"fmt"
)

// A device the server's Syncthing is configured to talk to, but that no
// DeviceLink of any user names, is an orphan: nobody can see it through the
// API and nobody can revoke it, while it keeps a slot in the engine's config
// and may still connect. One is left behind whenever the two sides come
// apart — PairDevice registers the device with Syncthing before saving the
// link (see there), a restore puts back a database older than a pairing, or,
// as happened here, renaming the application identifier left the old device
// on the machine with nothing pointing at it.
//
// Device IDs never leave this package: a real device ID is the one thing
// this project does not put in an API response, and the admin does not need
// it to clean up after one. The count is the whole answer.

// CountOrphanDevices reports how many devices in the engine's config belong
// to nobody.
func (s *Service) CountOrphanDevices(ctx context.Context) (int, error) {
	s.pairMu.RLock()
	defer s.pairMu.RUnlock()
	ids, err := s.orphanDeviceIDs(ctx)
	return len(ids), err
}

// RemoveOrphanDevices drops every one of them from the engine and reports
// how many went. Recomputed under the pairing lock, so a device being paired
// at that very moment — registered with Syncthing a few lines before its
// link is saved — is never mistaken for an orphan and removed from under the
// pairing.
func (s *Service) RemoveOrphanDevices(ctx context.Context, actorUserID uint) (int, error) {
	s.pairMu.Lock()
	defer s.pairMu.Unlock()
	ids, err := s.orphanDeviceIDs(ctx)
	if err != nil {
		return 0, err
	}
	removed := 0
	for _, id := range ids {
		if err := s.st.removeDevice(ctx, id); err != nil {
			return removed, fmt.Errorf("removing an orphan device: %w", err)
		}
		removed++
	}
	if removed > 0 {
		// Never the device ID, not even here (audit.go).
		plural := "s"
		if removed == 1 {
			plural = ""
		}
		s.audit(actorUserID, AuditDeviceRevoke, "orphan-devices",
			fmt.Sprintf("%d removido%s do motor de sincronização", removed, plural))
	}
	return removed, nil
}

// orphanDeviceIDs is everything in the engine's config minus the server's
// own device and every user's paired devices. Caller holds pairMu.
func (s *Service) orphanDeviceIDs(ctx context.Context) ([]string, error) {
	configured, err := s.st.configuredDeviceIDs(ctx)
	if err != nil {
		return nil, err
	}
	known := map[string]bool{}
	// The server's own device is in its own config and belongs to no user
	// by design; removing it would unregister the server from itself.
	if id := s.EngineStatus().DeviceID; id != "" {
		known[id] = true
	} else {
		return nil, fmt.Errorf("sync engine not ready: own device unknown")
	}
	owners, err := s.users.Gets(s.serverRoot, s.followExternalSymlinks)
	if err != nil {
		return nil, err
	}
	for _, o := range owners {
		devices, err := s.storage.ForUser(o.ID).ListDevices()
		// A user whose devices cannot be read would make every device of
		// theirs look like an orphan. Give up instead: better no answer
		// than removing someone's phone.
		if err != nil {
			return nil, fmt.Errorf("listing devices of user %d: %w", o.ID, err)
		}
		for _, d := range devices {
			known[d.STDeviceID] = true
		}
	}
	var orphans []string
	for _, id := range configured {
		if !known[id] {
			orphans = append(orphans, id)
		}
	}
	return orphans, nil
}
