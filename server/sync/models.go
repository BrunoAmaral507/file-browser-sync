// Package sync implements the "Sincronização" (sync) domain: synced folders
// and paired devices, orchestrating the Syncthing instance managed by the
// syncthingmgr package through its local REST API. It never imports
// Syncthing's internal packages — see docs/decisoes/fork-e-sync.md.
//
// The Device ID of a PAIRED device (DeviceLink.STDeviceID) is never exposed in
// an API response — it only travels in the server-to-server pairing exchange
// (see Service.PairDevice). The Folder ID (SyncFolder.STFolderID), by
// contrast, IS exposed to the authenticated owner: to sync at all, the local
// Syncthing in the desktop or mobile app has to register a folder under that
// EXACT ID (Syncthing matches folders across devices by ID, not by label or
// path) — see apps/packages/lv_sync_engine. Knowing the ID of your own folder
// grants no capability the owner does not already have through that same
// authenticated API, unlike another device's Device ID.
//
// Neither field uses `json:"-"`, because storm (our persistence layer) uses
// JSON as its default codec — a field marked `json:"-"` simply is not written
// to the database. Redacting a DeviceLink's Device ID before any HTTP response
// is an explicit responsibility of the http package (see
// http/sync_handlers.go), the same way users.User.Password is zeroed before
// renderJSON.
package sync

import (
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/users"
)

// Mode is how a SyncFolder replicates data with paired devices.
type Mode string

const (
	ModeBidirectional Mode = "bidirecional"
	ModeSendOnly      Mode = "somente-envio"
	ModeReceiveOnly   Mode = "somente-recepcao"
)

// AllowedFor reports whether p may have a folder in this mode: syncing
// reads, writes and deletes on the user's behalf, so it takes the
// permissions the same actions take by hand.
func (m Mode) AllowedFor(p users.Permissions) bool {
	if m != ModeReceiveOnly && !p.Download {
		return false
	}
	return m == ModeSendOnly || (p.Create && p.Modify && p.Delete)
}

// SyncFolder is a folder, inside its owner's Scope, kept in sync by the
// Syncthing sidecar.
type SyncFolder struct {
	ID          string `storm:"id" json:"id"`
	OwnerUserID uint   `storm:"index" json:"ownerUserId"`

	// STFolderID is the Syncthing-internal folder ID — intentionally NOT
	// redacted in API responses (see package doc): the owning client's own
	// Syncthing engine needs it to register a matching local folder.
	STFolderID string `json:"stFolderId"`

	Label string `json:"label"`
	// PathRelative is relative to the owner's users.User.Scope (never an
	// absolute host path — the API never accepts or returns one).
	PathRelative string `json:"path"`
	// FormerPaths are the addresses the folder was moved away from, reserved
	// while it exists; MovingFrom/MovingTo are the item being renamed (the
	// folder or one around it) while a move is under way (movefolder.go).
	// Not for clients: redactFolder in the http package blanks the three.
	FormerPaths []string `json:"formerPaths,omitempty"`
	MovingFrom  string   `json:"movingFrom,omitempty"`
	MovingTo    string   `json:"movingTo,omitempty"`

	Mode   Mode `json:"mode"`
	Paused bool `json:"paused"`
	// PausedReason is set when the server paused the folder on its own
	// (PausedReasonDiskMissing, see diskmonitor.go); empty for a pause the
	// owner chose, which nothing undoes automatically.
	PausedReason string `json:"pausedReason,omitempty"`
	// QuotaHeld is true while the owner's quota is full and the quota
	// monitor holds the folder: Syncthing runs it send-only, so what the
	// devices add or change waits, while their deletions are still applied
	// (see quotamonitor.go). Not a pause — downloads keep flowing.
	QuotaHeld bool `json:"quotaHeld,omitempty"`
	// VersionsToKeep mirrors the Syncthing "simple" versioner's keep count
	// for this folder (see stclient.go's versioningWithKeep) — always a
	// positive number once the folder exists; CreateFolder and the
	// EnsureFolderSyncSettings catch-up pass both normalize <= 0 to the
	// product default (5) before this is ever persisted.
	VersionsToKeep int `json:"versionsToKeep"`
	// MaxConflicts mirrors Syncthing's own folder-level maxConflicts: how
	// many ".sync-conflict-*" copies of a single file it keeps before it
	// stops creating more. Unlike VersionsToKeep, 0 is a real, meaningful
	// Syncthing value here (create no conflict copies at all — last writer
	// wins), so it is NOT normalized the same way: CreateFolder and
	// EnsureFolderSyncSettings only backfill a missing/never-configured
	// value (<= 0) to the product default (10, Syncthing's own factory
	// default) at creation/catch-up time; an explicit later edit via
	// SetFolderSettings is applied as-is, so a user can deliberately choose
	// 0.
	MaxConflicts int `json:"maxConflicts"`
	// IgnoreDelete mirrors Syncthing's own folder-level ignoreDelete: when
	// true, deletions are never propagated to this folder from other
	// devices — useful for an append-only/backup-style folder. false (the
	// Go zero value) is already Syncthing's own default, so unlike the two
	// fields above this never needs backfilling for pre-existing folders.
	IgnoreDelete bool      `json:"ignoreDelete"`
	CreatedAt    time.Time `json:"createdAt"`
}

// DeviceLink is a device (desktop app instance) paired to sync with an
// owner's folders.
type DeviceLink struct {
	ID          string `storm:"id" json:"id"`
	OwnerUserID uint   `storm:"index" json:"ownerUserId"`

	// STDeviceID is the real Syncthing device ID. Must be persisted (see
	// package doc); callers in the http package must blank it before
	// sending any response to a client.
	STDeviceID string `json:"stDeviceId"`

	Name     string    `json:"name"`
	Platform string    `json:"platform"`
	PairedAt time.Time `json:"pairedAt"`
	// There is no "last connected" here on purpose: this record is what we
	// store, and we store no presence history. What a client gets is
	// DeviceStatus.LastSeenAt, read from Syncthing at the moment of the
	// call and left out when it never connected. A LastConnectAt field did
	// live here, declared and never written by anything, and because
	// encoding/json ignores omitempty on a struct it shipped
	// "0001-01-01T00:00:00Z" to every client — removed 2026-11-27, seen on
	// the first real deployment.
}

// PairingToken is a short-lived, single-use, opaque code a device exchanges
// (together with its real Syncthing device ID, server-to-server) for a
// DeviceLink. It is what the QR code / pairing screen actually carries —
// never the real device ID.
// PairingToken is never rendered by any HTTP handler (the pairing-code
// endpoint returns a small ad-hoc struct instead), so unlike SyncFolder and
// DeviceLink it doesn't need a redaction step downstream — but the json tags
// still must not be "-", for the same storm-codec reason.
type PairingToken struct {
	Code        string    `storm:"id" json:"code"`
	OwnerUserID uint      `storm:"index" json:"ownerUserId"`
	ExpiresAt   time.Time `json:"expiresAt"`
	Used        bool      `json:"used"`
}
