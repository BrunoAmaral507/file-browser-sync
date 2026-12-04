package fbhttp

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"io"
	"net/http"
	"regexp"
	"sync"
	"time"
)

// An upload has an identity besides its path: two clients sending the same
// path (the phone's app and its background pass, two browser tabs) would
// otherwise continue each other's file, and an offset that happened to match
// joined the start of one to the end of the other. The client may choose it
// (Upload-Key) so it can find its own upload again after losing everything
// but the file; otherwise it is random. It travels in the query of the
// Location. A request without one (an older app) is let through.
const uploadIDParam = "upload"

var uploadKeyFormat = regexp.MustCompile(`^[A-Za-z0-9_-]{1,100}$`)

func newUploadID(r *http.Request) (id string, chosen bool, err error) {
	if key := r.Header.Get("Upload-Key"); uploadKeyFormat.MatchString(key) {
		return key, true, nil
	}
	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		return "", false, err
	}
	return hex.EncodeToString(b), false, nil
}

// otherUpload reports whether the request belongs to an upload that has
// since been replaced at the same path.
func otherUpload(r *http.Request, cache UploadCache, key string) bool {
	id := r.URL.Query().Get(uploadIDParam)
	return id != "" && id != cache.GetID(key)
}

// uploadLocks serializes the requests on one upload: starting it again
// truncates the temp file, and a chunk still being written then landed in
// the middle of the new one — right size, wrong content.
type uploadLocks struct {
	mu   sync.Mutex
	held map[string]*uploadLock
}

type uploadLock struct {
	ch      chan struct{}
	waiters int
}

var tusLocks = &uploadLocks{held: map[string]*uploadLock{}}

// lock waits for key; the error is the request having gone away.
func (l *uploadLocks) lock(ctx context.Context, key string) (func(), error) {
	l.mu.Lock()
	e := l.held[key]
	if e == nil {
		e = &uploadLock{ch: make(chan struct{}, 1)}
		l.held[key] = e
	}
	e.waiters++
	l.mu.Unlock()

	leave := func() {
		l.mu.Lock()
		if e.waiters--; e.waiters == 0 {
			delete(l.held, key)
		}
		l.mu.Unlock()
	}
	select {
	case e.ch <- struct{}{}:
		return func() { <-e.ch; leave() }, nil
	case <-ctx.Done():
		leave()
		return nil, ctx.Err()
	}
}

// uploadIdle is how long a chunk may go without a byte. A phone that lost
// its network sends nothing, not even a close, and its chunk would hold the
// upload's lock until TCP gave up.
const uploadIdle = 60 * time.Second

type idleReader struct {
	r  io.Reader
	rc *http.ResponseController
}

func (i idleReader) Read(p []byte) (int, error) {
	_ = i.rc.SetReadDeadline(time.Now().Add(uploadIdle))
	return i.r.Read(p)
}
