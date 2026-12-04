package sync

import (
	"context"
	"log"
	"sync"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
)

const (
	eventsLongPollTimeout = 60 * time.Second
	eventsRetryBackoff    = 2 * time.Second
	// eventsSubscriberBuffer bounds how far a slow subscriber can lag before
	// it starts missing events — this is a live-status stream, not a
	// guaranteed-delivery log, so a full buffer drops the event rather than
	// blocking the shared long-poll loop or other subscribers.
	eventsSubscriberBuffer = 32
)

// EventBroker runs a single shared long-poll against the Syncthing sidecar's
// /rest/events and fans each event out to every subscriber — deliberately
// one long-poll per process, not one per subscriber connection, since every
// subscriber (in practice, WebSocket clients) wants the same underlying
// event stream and Syncthing's own event log is not per-caller.
type EventBroker struct {
	engine engineClient

	mu        sync.Mutex
	subs      map[chan syncthingmgr.Event]struct{}
	startOnce sync.Once
}

func newEventBroker(engine engineClient) *EventBroker {
	return &EventBroker{
		engine: engine,
		subs:   make(map[chan syncthingmgr.Event]struct{}),
	}
}

// Subscribe starts the shared long-poll loop on first use and returns a
// channel of every event from that point on, plus a function to unsubscribe
// (callers must call it when done, e.g. on WebSocket disconnect, or the
// channel leaks). The loop itself runs for the process's lifetime — it is
// never stopped, only ever started once.
func (b *EventBroker) Subscribe() (<-chan syncthingmgr.Event, func()) {
	b.startOnce.Do(func() { go b.run(context.Background()) })

	ch := make(chan syncthingmgr.Event, eventsSubscriberBuffer)
	b.mu.Lock()
	b.subs[ch] = struct{}{}
	b.mu.Unlock()

	unsubscribe := func() {
		b.mu.Lock()
		delete(b.subs, ch)
		b.mu.Unlock()
	}
	return ch, unsubscribe
}

func (b *EventBroker) broadcast(ev syncthingmgr.Event) {
	b.mu.Lock()
	defer b.mu.Unlock()
	for ch := range b.subs {
		select {
		case ch <- ev:
		default: // slow subscriber: drop rather than block the poll loop
		}
	}
}

// run owns the single shared long-poll for the process's lifetime. A poll
// error (sidecar restarting, transient network hiccup) is logged and
// retried after a short backoff rather than propagated anywhere — there is
// no caller waiting synchronously on this loop.
//
// A restarted Syncthing process (admin-triggered or the supervisor's own
// crash recovery) resets its own event ID counter back to a low number —
// without resetting since here too, every future PollEvents call would ask
// for IDs the new process will never reach, permanently starving the event
// feed until the whole backend restarts. Since a poll error is the only
// signal available that something about the sidecar's state may have
// changed, since is reset to 0 whenever one occurs: on a real restart this
// is exactly the correct recovery; on a merely transient hiccup (sidecar
// never restarted) it costs one extra poll's worth of backlogged events
// re-delivered to subscribers, which is harmless for a live-status stream.
func (b *EventBroker) run(ctx context.Context) {
	var since int64
	for {
		events, err := b.engine.PollEvents(ctx, since, eventsLongPollTimeout)
		if err != nil {
			log.Printf("sync: events long-poll: %v", err)
			since = 0
			time.Sleep(eventsRetryBackoff)
			continue
		}
		for _, ev := range events {
			since = ev.ID
			b.broadcast(ev)
		}
	}
}
