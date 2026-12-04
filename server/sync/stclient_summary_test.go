package sync

import (
	"context"
	"errors"
	"net/http"
	"testing"
	"time"
)

// Syncthing too busy to answer: display gets the last state (marked
// stale), never an error, while decisions keep seeing the error.
func TestFolderSummaryOrLastFallsBackToLastAnswer(t *testing.T) {
	a := &stAPI{lastSummary: map[string]cachedSummary{
		"f":   {summary: stFolderSummary{State: "syncing", NeedTotalItems: 3}, at: time.Now()},
		"old": {summary: stFolderSummary{State: "idle"}, at: time.Now().Add(-time.Hour)},
	}, engine: failingEngine{}}

	got, err := a.folderSummaryOrLast(context.Background(), "f")
	if err != nil || got.State != "" || got.NeedTotalItems != 3 || !got.Stale {
		t.Fatalf("folderSummaryOrLast = %+v, %v; want the remembered counts, state unknown, stale", got, err)
	}
	if _, err := a.folderStatus(context.Background(), "f"); err == nil {
		t.Fatal("folderStatus (used for decisions) must not fall back")
	}
	if _, err := a.folderSummaryOrLast(context.Background(), "old"); err == nil {
		t.Fatal("an hour-old answer must not be shown as the state")
	}
	if _, err := a.folderSummaryOrLast(context.Background(), "never"); err == nil {
		t.Fatal("no remembered answer: the error stands")
	}
}

// failingEngine's client never gets an answer, like Syncthing busy past
// the 10 s client timeout.
type failingEngine struct{ engineClient }

func (failingEngine) Client() (*http.Client, string) {
	return &http.Client{Transport: timeoutTransport{}}, "http://syncthing.local"
}

type timeoutTransport struct{}

func (timeoutTransport) RoundTrip(*http.Request) (*http.Response, error) {
	return nil, errors.New("Client.Timeout exceeded while awaiting headers")
}
