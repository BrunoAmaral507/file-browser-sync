package syncthingmgr

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"time"
)

// eventsPollSlack is added on top of the requested long-poll timeout when
// bounding the HTTP request itself — Syncthing holds the connection open for
// up to `timeout`, so the client's own deadline needs headroom on top of
// that or it aborts requests Syncthing was about to answer normally.
const eventsPollSlack = 10 * time.Second

// Event mirrors one entry of Syncthing's GET /rest/events response. Data is
// kept as raw JSON rather than unmarshaled into a specific shape because its
// fields vary by Type, and this package never imports Syncthing's internal
// event types (see the package doc in engine.go for why).
type Event struct {
	ID   int64           `json:"id"`
	Type string          `json:"type"`
	Time time.Time       `json:"time"`
	Data json.RawMessage `json:"data"`
}

// FolderID extracts the "folder" field from Data, when the event carries
// one — not every Syncthing event type is scoped to a single folder (e.g.
// device connection events are not), so callers must check the second
// return value before trusting the first.
func (e Event) FolderID() (string, bool) {
	if len(e.Data) == 0 {
		return "", false
	}
	var payload struct {
		Folder string `json:"folder"`
	}
	if err := json.Unmarshal(e.Data, &payload); err != nil || payload.Folder == "" {
		return "", false
	}
	return payload.Folder, true
}

// PollEvents performs one long-poll against Syncthing's /rest/events,
// returning every event with ID greater than since. Syncthing holds the
// request open for up to timeout waiting for a new event before answering
// (possibly with an empty array) — callers are expected to call this in a
// loop, feeding the last event's ID back in as since.
func (e *Engine) PollEvents(ctx context.Context, since int64, timeout time.Duration) ([]Event, error) {
	reqCtx, cancel := context.WithTimeout(ctx, timeout+eventsPollSlack)
	defer cancel()

	url := fmt.Sprintf("%s/rest/events?since=%d&timeout=%d",
		e.baseURL, since, int64(timeout.Seconds()))
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}

	resp, err := e.eventsClient.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("syncthing api GET /rest/events: status %d", resp.StatusCode)
	}

	var events []Event
	if err := json.NewDecoder(resp.Body).Decode(&events); err != nil {
		return nil, fmt.Errorf("decoding events: %w", err)
	}
	return events, nil
}
