package sync

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strconv"
	"sync"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
)

// engineClient is the subset of *syncthingmgr.Engine this package needs.
// Declared here (rather than depending on syncthingmgr.Engine's concrete
// type directly) so this package only depends on the shape it actually
// uses, and so tests can substitute a fake.
type engineClient interface {
	Client() (*http.Client, string)
	Status() syncthingmgr.Status
	Restart(ctx context.Context) error
	RecentLogs() []string
	PollEvents(ctx context.Context, since int64, timeout time.Duration) ([]syncthingmgr.Event, error)
}

// stAPI wraps the small slice of Syncthing's REST config API this package
// calls to register/remove folders and devices. Field names mirror
// lib/config's FolderConfiguration/DeviceConfiguration JSON exactly (see
// docs/decisoes/fork-e-sync.md for why this package never imports that
// package directly instead).
type stAPI struct {
	engine engineClient

	// folderMu guards folderLocks, and folderLocks holds one *sync.Mutex per
	// Syncthing folder ID — see lockFolder.
	folderMu    sync.Mutex
	folderLocks map[string]*sync.Mutex

	// summaryMu guards lastSummary: each folder's last /rest/db/status that
	// answered, for folderSummaryOrLast.
	summaryMu   sync.Mutex
	lastSummary map[string]cachedSummary
}

type cachedSummary struct {
	summary stFolderSummary
	at      time.Time
}

// staleSummaryMaxAge is how old a remembered status may be and still be
// shown while Syncthing is too busy to answer.
const staleSummaryMaxAge = 15 * time.Minute

// lockFolder returns the mutex for one Syncthing folder ID, creating it on
// first use. shareFolderWithDevice reads a folder's config, appends a
// device, and writes the list back — two calls racing for the SAME
// folder (e.g. two devices paired for the same owner in quick succession)
// can otherwise lose one device's share: the second write overwrites the
// first with a Devices list that never saw it. Locking is per-folder (not
// one global mutex) so sharing N different folders — the common case,
// PairDevice does exactly this across all of an owner's folders — stays
// concurrent.
func (a *stAPI) lockFolder(stFolderID string) *sync.Mutex {
	a.folderMu.Lock()
	defer a.folderMu.Unlock()
	if a.folderLocks == nil {
		a.folderLocks = make(map[string]*sync.Mutex)
	}
	mu, ok := a.folderLocks[stFolderID]
	if !ok {
		mu = &sync.Mutex{}
		a.folderLocks[stFolderID] = mu
	}
	return mu
}

type stFolderDevice struct {
	DeviceID string `json:"deviceID"`
	// ReadOnly: this device's changes are refused (our Syncthing patch 0003).
	ReadOnly bool `json:"readOnly"`
}

type stFolderVersioning struct {
	Type   string            `json:"type"`
	Params map[string]string `json:"params"`
}

// defaultVersionsToKeep is applied whenever a caller doesn't specify a
// positive keep count. Every folder this package creates uses Syncthing's
// "simple" versioner (keeps the last N versions of an edited/deleted file in
// .stversions/ inside the folder itself, no time-based expiry) — unlike
// "trashcan" it also covers overwritten edits, not just deletions, and
// unlike "staggered" it needs no extra configuration UI to be useful beyond
// the single keep count. Since .stversions/ lives inside the owner's Scope,
// server/quota already counts it against the owner's quota with no code
// changes needed there.
const defaultVersionsToKeep = 5

// defaultMaxConflicts matches Syncthing's own factory default for a folder's
// maxConflicts (how many ".sync-conflict-*" copies of one file it keeps
// before it stops creating more) — used to backfill folders created before
// this field was tracked, or when a caller doesn't specify a positive value.
// Unlike versionsToKeep, 0 is itself a meaningful Syncthing value (create no
// conflict copies at all), so this fallback is only applied by callers that
// explicitly opt into it (CreateFolder, EnsureFolderSyncSettings) — never
// silently inside a shared helper the way versioningFor normalizes keep, or a
// deliberate later edit to 0 could never stick.
const defaultMaxConflicts = 10

// versioningFor builds the "simple" versioner config from the owner's
// retention policy: keep per file, plus cleanoutDays when the policy has an
// age limit, so Syncthing expires versions it creates itself too. The
// totals (bytes, files) have no Syncthing equivalent — the version pruner
// (versionprune.go) enforces those.
func versioningFor(p retention.Policy) *stFolderVersioning {
	p = p.Normalized()
	params := map[string]string{"keep": strconv.Itoa(p.KeepPerFile)}
	if p.MaxAgeDays > 0 {
		params["cleanoutDays"] = strconv.Itoa(p.MaxAgeDays)
	}
	return &stFolderVersioning{Type: "simple", Params: params}
}

type stFolder struct {
	ID           string              `json:"id"`
	Label        string              `json:"label"`
	Path         string              `json:"path"`
	Type         string              `json:"type"`
	Devices      []stFolderDevice    `json:"devices"`
	Versioning   *stFolderVersioning `json:"versioning,omitempty"`
	MaxConflicts int                 `json:"maxConflicts"`
	IgnoreDelete bool                `json:"ignoreDelete"`
	// FSWatcherDelayS: see watcherDelayS.
	FSWatcherDelayS int `json:"fsWatcherDelayS"`
}

// watcherDelayS is how long Syncthing's folder watcher gathers changes
// before scanning them. Its default (10 s) made a file deleted or edited on
// the web reach the devices 10-15 s later; at 2 s it takes a second or
// three, and a file being written continuously is still grouped (up to
// 12 s). The desktop app uses the same value (SyncthingLocalEngine).
const watcherDelayS = 2

// stFileVersion mirrors one entry of Syncthing's GET /rest/folder/versions
// response for a single file.
type stFileVersion struct {
	VersionTime time.Time `json:"versionTime"`
	ModTime     time.Time `json:"modTime"`
	Size        int64     `json:"size"`
}

type stDevice struct {
	DeviceID  string   `json:"deviceID"`
	Name      string   `json:"name"`
	Addresses []string `json:"addresses"`
}

func (m Mode) syncthingType() string {
	switch m {
	case ModeSendOnly:
		return "sendonly"
	case ModeReceiveOnly:
		return "receiveonly"
	default:
		return "sendreceive"
	}
}

func (a *stAPI) do(ctx context.Context, method, path string, body any) error {
	client, baseURL := a.engine.Client()

	var reader *bytes.Reader
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return err
		}
		reader = bytes.NewReader(b)
	} else {
		reader = bytes.NewReader(nil)
	}

	req, err := http.NewRequestWithContext(ctx, method, baseURL+path, reader)
	if err != nil {
		return err
	}
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}

	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("syncthing api %s %s: %w", method, path, err)
	}
	defer resp.Body.Close()

	if resp.StatusCode >= 300 {
		return fmt.Errorf("syncthing api %s %s: status %d", method, path, resp.StatusCode)
	}
	return nil
}

// addFolder registers a new folder with the Syncthing sidecar. path is an
// absolute path on the HOST filesystem the sidecar process can see — the
// caller (Service) is responsible for resolving it from the owner's Scope.
func (a *stAPI) addFolder(ctx context.Context, stFolderID, label, path string, mode Mode, deviceIDs []string, policy retention.Policy, maxConflicts int, ignoreDelete bool) error {
	devices := make([]stFolderDevice, 0, len(deviceIDs))
	for _, id := range deviceIDs {
		devices = append(devices, stFolderDevice{DeviceID: id})
	}
	return a.do(ctx, http.MethodPost, "/rest/config/folders", stFolder{
		ID:           stFolderID,
		Label:        label,
		Path:         path,
		Type:         mode.syncthingType(),
		Devices:      devices,
		Versioning:   versioningFor(policy),
		MaxConflicts: maxConflicts,
		IgnoreDelete: ignoreDelete,

		FSWatcherDelayS: watcherDelayS,
	})
}

func (a *stAPI) removeFolder(ctx context.Context, stFolderID string) error {
	return a.do(ctx, http.MethodDelete, "/rest/config/folders/"+stFolderID, nil)
}

// setFolderType switches a folder's Syncthing type ("sendonly",
// "sendreceive", "receiveonly") without touching anything else — how the
// quota monitor holds a folder and lets it go.
// setFolderType switches a folder's type and confirms Syncthing kept it.
// Seen in a test: holding and releasing a folder a second apart left it
// "sendonly" with the release recorded as done — the folder then never
// received anything again. So the change is read back and re-applied until
// it sticks; CheckQuotas also re-checks every folder's type each pass
// (folderType), for any drift that gets past this.
func (a *stAPI) setFolderType(ctx context.Context, stFolderID, folderType string) error {
	mu := a.lockFolder(stFolderID) // serialized with shareFolderWithDevice's read-modify-write
	mu.Lock()
	defer mu.Unlock()
	var got string
	for attempt := 0; attempt < 5; attempt++ {
		if err := a.do(ctx, http.MethodPatch, "/rest/config/folders/"+stFolderID, map[string]string{"type": folderType}); err != nil {
			return err
		}
		var err error
		if got, err = a.folderType(ctx, stFolderID); err == nil && got == folderType {
			return nil
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(time.Duration(attempt+1) * 300 * time.Millisecond):
		}
	}
	return fmt.Errorf("syncthing kept folder %s as %q, not %q", stFolderID, got, folderType)
}

// folderType is a folder's type as Syncthing's config has it right now.
func (a *stAPI) folderType(ctx context.Context, stFolderID string) (string, error) {
	var cfg struct {
		Type string `json:"type"`
	}
	err := a.getJSON(ctx, "/rest/config/folders/"+stFolderID, &cfg)
	return cfg.Type, err
}

// stNeedFile is the part of a GET /rest/db/need entry the quota monitor
// reads: which file a device changed and whether the change is a deletion.
type stNeedFile struct {
	Name    string `json:"name"`
	Type    string `json:"type"`
	Deleted bool   `json:"deleted"`
}

// neededFiles lists everything the devices have that this server has not
// applied — in a send-only folder, every change the devices made.
func (a *stAPI) neededFiles(ctx context.Context, stFolderID string) ([]stNeedFile, error) {
	const perPage = 1000
	var out []stNeedFile
	for page := 1; ; page++ {
		var resp struct {
			Progress []stNeedFile `json:"progress"`
			Queued   []stNeedFile `json:"queued"`
			Rest     []stNeedFile `json:"rest"`
		}
		path := fmt.Sprintf("/rest/db/need?folder=%s&page=%d&perpage=%d", url.QueryEscape(stFolderID), page, perPage)
		if err := a.getJSON(ctx, path, &resp); err != nil {
			return nil, err
		}
		n := len(resp.Progress) + len(resp.Queued) + len(resp.Rest)
		out = append(out, resp.Progress...)
		out = append(out, resp.Queued...)
		out = append(out, resp.Rest...)
		if n < perPage {
			return out, nil
		}
	}
}

// patchFolder changes only the given fields of a folder. Serialized per
// folder: Syncthing's own PATCH is a read followed by a write.
func (a *stAPI) patchFolder(ctx context.Context, stFolderID string, body any) error {
	mu := a.lockFolder(stFolderID)
	mu.Lock()
	defer mu.Unlock()
	return a.do(ctx, http.MethodPatch, "/rest/config/folders/"+stFolderID, body)
}

func (a *stAPI) pauseFolder(ctx context.Context, stFolderID string, paused bool) error {
	return a.patchFolder(ctx, stFolderID, map[string]bool{"paused": paused})
}

// setFolderPath makes Syncthing run a folder at path. Its index is kept by
// folder ID, so files that only changed address are not sent again.
func (a *stAPI) setFolderPath(ctx context.Context, stFolderID, path string, paused bool) error {
	return a.patchFolder(ctx, stFolderID, stFolderPlace{Path: path, Paused: paused})
}

type stFolderPlace struct {
	Path   string `json:"path"`
	Paused bool   `json:"paused"`
}

// folderPlace is where Syncthing's config has a folder right now.
func (a *stAPI) folderPlace(ctx context.Context, stFolderID string) (cfg stFolderPlace, err error) {
	err = a.getJSON(ctx, "/rest/config/folders/"+stFolderID, &cfg)
	return cfg, err
}

// setFolderIncomingQuota tells Syncthing how many more bytes this folder
// may pull in, which our patch (patches/syncthing/0002-*) applies per file.
// 0 means no budget. PATCH, never PUT: PUT starts from the DEFAULT folder
// and silently resets every field the body does not carry
// (third_party/syncthing/lib/api/confighandler.go).
func (a *stAPI) setFolderIncomingQuota(ctx context.Context, stFolderID string, budget int64) error {
	return a.patchFolder(ctx, stFolderID, map[string]int64{"maxIncomingBytes": budget})
}

// rescanFolder asks Syncthing to scan a folder now (POST /rest/db/scan). A
// scan re-runs the folder's health check, which is what clears a "folder
// marker missing" error once the marker is back — otherwise Syncthing only
// retries on its own rescan interval (an hour by default).
func (a *stAPI) rescanFolder(ctx context.Context, stFolderID string) error {
	return a.do(ctx, http.MethodPost, "/rest/db/scan?folder="+url.QueryEscape(stFolderID), nil)
}

// rescanPath scans one path inside a folder — a single file, or a whole
// subtree when it is a directory. The "sub" parameter is what keeps this
// cheap enough to run after every write through our own API, instead of
// walking a library that may hold a million files.
func (a *stAPI) rescanPath(ctx context.Context, stFolderID, relPath string) error {
	q := url.Values{"folder": {stFolderID}, "sub": {relPath}}
	return a.do(ctx, http.MethodPost, "/rest/db/scan?"+q.Encode(), nil)
}

// stFolderSyncSettings is the subset of a folder's Syncthing config this
// package lets the owner tune after creation (see
// Service.SetFolderSettings/EnsureFolderSyncSettings) — a PATCH body, not
// the full stFolder, so it never touches Devices or other fields the way a
// naive PUT would (Syncthing's config PATCH merges by top-level key).
type stFolderSyncSettings struct {
	Versioning      *stFolderVersioning `json:"versioning"`
	MaxConflicts    int                 `json:"maxConflicts"`
	IgnoreDelete    bool                `json:"ignoreDelete"`
	FSWatcherDelayS int                 `json:"fsWatcherDelayS"`
}

func (a *stAPI) setFolderSyncSettings(ctx context.Context, stFolderID string, policy retention.Policy, maxConflicts int, ignoreDelete bool) error {
	return a.patchFolder(ctx, stFolderID, stFolderSyncSettings{
		Versioning:      versioningFor(policy),
		MaxConflicts:    maxConflicts,
		IgnoreDelete:    ignoreDelete,
		FSWatcherDelayS: watcherDelayS,
	})
}

func (a *stAPI) addDevice(ctx context.Context, deviceID, name string) error {
	return a.do(ctx, http.MethodPost, "/rest/config/devices", stDevice{
		DeviceID: deviceID,
		Name:     name,
	})
}

func (a *stAPI) removeDevice(ctx context.Context, deviceID string) error {
	return a.do(ctx, http.MethodDelete, "/rest/config/devices/"+deviceID, nil)
}

// shareFolderWithDevice adds a device to an already-registered folder's
// device list (PATCH replaces only the fields present in the body, but
// Devices is a whole-slice field in Syncthing's config, so this reads the
// current list first to append rather than clobber it). Never PUT: it resets
// what stFolder does not carry, such as paused and maxIncomingBytes.
func (a *stAPI) shareFolderWithDevice(ctx context.Context, stFolderID, deviceID string) error {
	mu := a.lockFolder(stFolderID)
	mu.Lock()
	defer mu.Unlock()

	client, baseURL := a.engine.Client()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/rest/config/folders/"+stFolderID, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("syncthing api GET folder %s: %w", stFolderID, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return fmt.Errorf("syncthing api GET folder %s: status %d", stFolderID, resp.StatusCode)
	}

	var folder stFolder
	if err := json.NewDecoder(resp.Body).Decode(&folder); err != nil {
		return fmt.Errorf("decoding folder %s: %w", stFolderID, err)
	}

	for _, d := range folder.Devices {
		if d.DeviceID == deviceID {
			return nil // already shared
		}
	}
	folder.Devices = append(folder.Devices, stFolderDevice{DeviceID: deviceID})

	return a.do(ctx, http.MethodPatch, "/rest/config/folders/"+stFolderID, map[string]any{"devices": folder.Devices})
}

// listVersions returns every retained old version Syncthing's versioner is
// holding for stFolderID, keyed by path relative to the folder root.
func (a *stAPI) listVersions(ctx context.Context, stFolderID string) (map[string][]stFileVersion, error) {
	client, baseURL := a.engine.Client()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet,
		baseURL+"/rest/folder/versions?folder="+stFolderID, nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("syncthing api GET folder versions %s: %w", stFolderID, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return nil, fmt.Errorf("syncthing api GET folder versions %s: status %d", stFolderID, resp.StatusCode)
	}

	var versions map[string][]stFileVersion
	if err := json.NewDecoder(resp.Body).Decode(&versions); err != nil {
		return nil, fmt.Errorf("decoding versions for %s: %w", stFolderID, err)
	}
	return versions, nil
}

// restoreVersion asks Syncthing's versioner to restore path (relative to the
// folder root) to the version taken at versionTime. Syncthing's response
// lists any per-file restore errors as a map[path]message; a non-empty
// message for the requested path is surfaced as an error here.
func (a *stAPI) restoreVersion(ctx context.Context, stFolderID, path string, versionTime time.Time) error {
	client, baseURL := a.engine.Client()

	body, err := json.Marshal(map[string]time.Time{path: versionTime})
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost,
		baseURL+"/rest/folder/versions?folder="+stFolderID, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")

	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("syncthing api POST folder versions %s: %w", stFolderID, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return fmt.Errorf("syncthing api POST folder versions %s: status %d", stFolderID, resp.StatusCode)
	}

	var errs map[string]string
	if err := json.NewDecoder(resp.Body).Decode(&errs); err != nil {
		return fmt.Errorf("decoding restore result for %s: %w", stFolderID, err)
	}
	if msg, ok := errs[path]; ok && msg != "" {
		return fmt.Errorf("syncthing: restoring %s: %s", path, msg)
	}
	return nil
}

// folderStatus returns Syncthing's own current state for a folder ("idle",
// "scanning", "syncing", "scan-waiting", "sync-waiting", "sync-preparing" or
// "error" — see lib/model/folderstate.go) via GET /rest/db/status. Used to
// seed a client's live status display with the REAL current state instead
// of leaving it unknown until the next StateChanged event: Syncthing only
// emits that event on a transition (lib/model/folderstate.go's setState
// no-ops if the state didn't change), so a folder already idle before a
// client (re)connects to the event stream never gets one.
func (a *stAPI) folderStatus(ctx context.Context, stFolderID string) (string, error) {
	summary, err := a.folderSummary(ctx, stFolderID)
	if err != nil {
		return "", err
	}
	return summary.State, nil
}

// stFolderSummary is the subset of Syncthing's GET /rest/db/status response
// (lib/model/folder_summary.go FolderSummary) this package reads.
type stFolderSummary struct {
	State          string    `json:"state"`
	StateChanged   time.Time `json:"stateChanged"`
	NeedTotalItems int       `json:"needTotalItems"`
	// NeedBytes is how much this server still has to download to be in
	// sync — what the devices announced and it has not fetched yet.
	NeedBytes int64 `json:"needBytes"`
	// Errors is how many files Syncthing failed to sync on its last pull
	// (the same list /rest/folder/errors returns). The folder's own state
	// stays "idle" meanwhile — this is the only summary-level signal.
	Errors int `json:"errors"`
	// Stale is set (never by Syncthing) when this is the last answer
	// remembered by folderSummaryOrLast, not a fresh one.
	Stale bool `json:"-"`
}

func (a *stAPI) folderSummary(ctx context.Context, stFolderID string) (stFolderSummary, error) {
	var summary stFolderSummary
	err := a.getJSON(ctx, "/rest/db/status?folder="+url.QueryEscape(stFolderID), &summary)
	if err == nil {
		a.summaryMu.Lock()
		if a.lastSummary == nil {
			a.lastSummary = map[string]cachedSummary{}
		}
		a.lastSummary[stFolderID] = cachedSummary{summary: summary, at: time.Now()}
		a.summaryMu.Unlock()
	}
	return summary, err
}

// folderSummaryOrLast is folderSummary for display: when Syncthing is too
// busy to answer in time — /rest/db/status took over 10 s for every folder
// while one user's folder synced 1 GB to a slow USB disk — it returns the
// last answer (Stale set) instead of an error, so nobody's page turns into
// "could not load" because of someone else's transfer. Decisions (the disk
// monitor) keep using folderSummary/folderStatus, which are always fresh.
func (a *stAPI) folderSummaryOrLast(ctx context.Context, stFolderID string) (stFolderSummary, error) {
	summary, err := a.folderSummary(ctx, stFolderID)
	if err == nil {
		return summary, nil
	}
	a.summaryMu.Lock()
	cached, ok := a.lastSummary[stFolderID]
	a.summaryMu.Unlock()
	if ok && time.Since(cached.at) < staleSummaryMaxAge {
		cached.summary.Stale = true
		// The state itself is not repeated: a remembered "idle" showed
		// "Em dia" while 117 MiB were still on their way. Unknown reads
		// "Verificando…" — true; the counts are still worth showing.
		cached.summary.State = ""
		return cached.summary, nil
	}
	return summary, err
}

// stFolderStats mirrors one entry of GET /rest/stats/folder
// (lib/stats/folder.go FolderStatistics): when Syncthing last finished
// scanning the folder and when it last changed a file in it.
type stFolderStats struct {
	LastFile struct {
		At time.Time `json:"at"`
	} `json:"lastFile"`
	LastScan time.Time `json:"lastScan"`
}

// folderStats returns statistics for every folder, keyed by Syncthing
// folder ID (the endpoint has no per-folder filter).
func (a *stAPI) folderStats(ctx context.Context) (map[string]stFolderStats, error) {
	stats := map[string]stFolderStats{}
	err := a.getJSON(ctx, "/rest/stats/folder", &stats)
	return stats, err
}

// connectedDevices returns, per real Syncthing device ID, whether that
// device currently has a live connection (GET /rest/system/connections,
// lib/model/model.go ConnectionStats). Device IDs never leave this package
// unmapped — callers translate them back to DeviceLink IDs.
func (a *stAPI) connectedDevices(ctx context.Context) (map[string]bool, error) {
	var body struct {
		Connections map[string]struct {
			Connected bool `json:"connected"`
		} `json:"connections"`
	}
	if err := a.getJSON(ctx, "/rest/system/connections", &body); err != nil {
		return nil, err
	}
	res := make(map[string]bool, len(body.Connections))
	for id, c := range body.Connections {
		res[id] = c.Connected
	}
	return res, nil
}

// deviceLastSeen returns, per real Syncthing device ID, when that device
// was last connected (GET /rest/stats/device, lib/stats/device.go). A
// device never seen is left out of the map.
func (a *stAPI) deviceLastSeen(ctx context.Context) (map[string]time.Time, error) {
	var body map[string]struct {
		LastSeen time.Time `json:"lastSeen"`
	}
	if err := a.getJSON(ctx, "/rest/stats/device", &body); err != nil {
		return nil, err
	}
	res := make(map[string]time.Time, len(body))
	for id, d := range body {
		// Never seen is 1970-01-01 on purpose, not the zero time
		// (lib/stats/device.go GetLastSeen) — passed on, it reads as
		// "sem conectar há 57 anos" instead of "ainda não conectou".
		if d.LastSeen.Unix() <= 0 {
			continue
		}
		res[id] = d.LastSeen
	}
	return res, nil
}

// defaultSyncPort is Syncthing's own out-of-the-box sync port, and what
// "default" in listenAddresses resolves to.
const defaultSyncPort = 22000

// listenPort reports the TCP port this Syncthing accepts sync connections
// on, read from its own configuration. Clients dial it directly instead of
// waiting for discovery to find the server (syncServerDeviceHandler).
func (a *stAPI) listenPort(ctx context.Context) (int, error) {
	var opts struct {
		ListenAddresses []string `json:"listenAddresses"`
	}
	if err := a.getJSON(ctx, "/rest/config/options", &opts); err != nil {
		return 0, err
	}
	return listenPortFrom(opts.ListenAddresses), nil
}

// listenPortFrom picks the TCP port out of Syncthing's listenAddresses.
// Its default value is the literal "default" (not an address), and a
// deployment may list quic:// or a relay too — anything with no usable
// tcp:// port means the port Syncthing itself would use.
func listenPortFrom(addrs []string) int {
	for _, addr := range addrs {
		u, err := url.Parse(addr)
		if err != nil || u.Scheme != "tcp" {
			continue
		}
		if p, err := strconv.Atoi(u.Port()); err == nil && p > 0 {
			return p
		}
	}
	return defaultSyncPort
}

// stEngineOptions is the slice of Syncthing's global configuration this
// server owns. Field names mirror lib/config/optionsconfiguration.go's
// JSON exactly, like every other struct here.
//
// ListenAddresses is omitted when empty so a deployment that did not pick
// a port keeps whatever Syncthing has (its default is the literal
// "default", not an address — overwriting that with "" would leave the
// server listening nowhere).
type stEngineOptions struct {
	ListenAddresses       []string `json:"listenAddresses,omitempty"`
	GlobalAnnounceEnabled bool     `json:"globalAnnounceEnabled"`
	RelaysEnabled         bool     `json:"relaysEnabled"`
	NATEnabled            bool     `json:"natEnabled"`
	CrashReportingEnabled bool     `json:"crashReportingEnabled"`
	URAccepted            int      `json:"urAccepted"`
}

// setOptions applies the global options above.
//
// PATCH, never PUT: Syncthing's PUT for this resource starts from a
// defaults-filled OptionsConfiguration (confighandler.go registerOptions),
// so it would reset every option we do not name — the same trap as
// devices and folders.
func (a *stAPI) setOptions(ctx context.Context, opts stEngineOptions) error {
	return a.do(ctx, http.MethodPatch, "/rest/config/options", opts)
}

// getJSON performs a GET against the local Syncthing REST API and decodes
// the JSON response into out.
func (a *stAPI) getJSON(ctx context.Context, path string, out any) error {
	client, baseURL := a.engine.Client()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+path, nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return fmt.Errorf("syncthing api GET %s: %w", path, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return fmt.Errorf("syncthing api GET %s: status %d", path, resp.StatusCode)
	}
	if err := json.NewDecoder(resp.Body).Decode(out); err != nil {
		return fmt.Errorf("decoding %s: %w", path, err)
	}
	return nil
}

// stFileError mirrors one entry of Syncthing's GET /rest/folder/errors
// response — a specific file it failed to pull, and why.
type stFileError struct {
	Path string `json:"path"`
	Err  string `json:"error"`
}

// folderErrors returns every file-level pull error Syncthing currently has
// recorded for stFolderID (see lib/model/folder_sendrecv.go's pullErrors —
// replaced on each pull iteration, not accumulated forever) via GET
// /rest/folder/errors. Fetches everything in one request: Syncthing
// defaults perpage to 65536 when the query omits page/perpage
// (lib/api/api.go's getPagingParams), and a folder's error list in practice
// never approaches that, so there's no reason to thread pagination up
// through Service/the HTTP API for a list this small.
func (a *stAPI) folderErrors(ctx context.Context, stFolderID string) ([]stFileError, error) {
	client, baseURL := a.engine.Client()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet,
		baseURL+"/rest/folder/errors?folder="+url.QueryEscape(stFolderID), nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("syncthing api GET folder errors %s: %w", stFolderID, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return nil, fmt.Errorf("syncthing api GET folder errors %s: status %d", stFolderID, resp.StatusCode)
	}

	var body struct {
		Errors []stFileError `json:"errors"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&body); err != nil {
		return nil, fmt.Errorf("decoding folder errors for %s: %w", stFolderID, err)
	}
	return body.Errors, nil
}

// stIgnores mirrors Syncthing's GET/POST /rest/db/ignores request/response
// body. "expanded" (include-resolved patterns) exists in Syncthing's
// response too but is never requested here — this package only round-trips
// the raw, user-authored pattern lines.
type stIgnores struct {
	Ignore []string `json:"ignore"`
}

// getIgnores returns stFolderID's current .stignore pattern lines (nil, not
// an error, if none are set — Syncthing omits "ignore" entirely in that
// case).
func (a *stAPI) getIgnores(ctx context.Context, stFolderID string) ([]string, error) {
	client, baseURL := a.engine.Client()

	req, err := http.NewRequestWithContext(ctx, http.MethodGet,
		baseURL+"/rest/db/ignores?folder="+url.QueryEscape(stFolderID), nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("syncthing api GET ignores %s: %w", stFolderID, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 300 {
		return nil, fmt.Errorf("syncthing api GET ignores %s: status %d", stFolderID, resp.StatusCode)
	}

	var ignores stIgnores
	if err := json.NewDecoder(resp.Body).Decode(&ignores); err != nil {
		return nil, fmt.Errorf("decoding ignores for %s: %w", stFolderID, err)
	}
	return ignores.Ignore, nil
}

// setIgnores replaces stFolderID's entire .stignore pattern list with
// patterns (Syncthing's endpoint is a full replace, not a merge/append).
func (a *stAPI) setIgnores(ctx context.Context, stFolderID string, patterns []string) error {
	if patterns == nil {
		patterns = []string{}
	}
	return a.do(ctx, http.MethodPost, "/rest/db/ignores?folder="+url.QueryEscape(stFolderID),
		stIgnores{Ignore: patterns})
}

// configuredDeviceIDs lists every device in this Syncthing's configuration
// (GET /rest/config/devices), the server's own included — which devices the
// engine is willing to talk to, as opposed to which ones anyone here still
// has a DeviceLink for. See orphans.go.
func (a *stAPI) configuredDeviceIDs(ctx context.Context) ([]string, error) {
	var body []struct {
		DeviceID string `json:"deviceID"`
	}
	if err := a.getJSON(ctx, "/rest/config/devices", &body); err != nil {
		return nil, err
	}
	ids := make([]string, 0, len(body))
	for _, d := range body {
		if d.DeviceID != "" {
			ids = append(ids, d.DeviceID)
		}
	}
	return ids, nil
}
