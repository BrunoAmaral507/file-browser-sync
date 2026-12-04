package sync

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
)

// A user never learns how full the server's disk is, nor where on it
// their files live.
func TestPublicSyncError(t *testing.T) {
	t.Parallel()
	abs := "/srv/users/ana/fotos"
	full := `syncing: insufficient space in folder "fotos" (abc) (/srv/users/ana/fotos): current 0 B < required 1.0 MB`
	if got := PublicSyncError(full, abs); got != ServerStorageUnavailable {
		t.Fatalf("full disk: %q", got)
	}
	if got := PublicSyncError("write /srv/x/y: no space left on device", ""); got != ServerStorageUnavailable {
		t.Fatalf("ENOSPC: %q", got)
	}
	perm := "open /srv/users/ana/fotos/a/b.jpg: permission denied"
	if got := PublicSyncError(perm, abs); got != "open /a/b.jpg: permission denied" {
		t.Fatalf("path not cut: %q", got)
	}
}

func TestPublicEvent(t *testing.T) {
	t.Parallel()
	ev := syncthingmgr.Event{Type: "FolderErrors", Data: json.RawMessage(
		`{"folder":"abc","errors":[{"path":"a.bin","error":"insufficient space in folder (/srv/users/ana/fotos): current 0 B < required 1 MB"}]}`)}
	out := string(PublicEvent(ev, "/srv/users/ana/fotos").Data)
	if strings.Contains(out, "/srv") || strings.Contains(out, "0 B") || !strings.Contains(out, ServerStorageUnavailable) {
		t.Fatalf("FolderErrors not cleaned: %s", out)
	}
	ev = syncthingmgr.Event{Type: "ItemFinished", Data: json.RawMessage(
		`{"folder":"abc","item":"x","error":"open /srv/users/ana/fotos/x: permission denied"}`)}
	if out := string(PublicEvent(ev, "/srv/users/ana/fotos").Data); strings.Contains(out, "/srv") {
		t.Fatalf("ItemFinished not cleaned: %s", out)
	}
	plain := syncthingmgr.Event{Type: "StateChanged", Data: json.RawMessage(`{"folder":"abc","to":"idle"}`)}
	if got := PublicEvent(plain, "/srv"); string(got.Data) != string(plain.Data) {
		t.Fatalf("event without error changed: %s", got.Data)
	}
}
