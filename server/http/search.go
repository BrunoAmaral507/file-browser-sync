package fbhttp

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"sync"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/search"
)

const searchPingInterval = 5

var searchHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	response := make(chan map[string]interface{})
	ctx, cancel := context.WithCancelCause(r.Context())
	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		// Avoid connection timeout
		timeout := time.NewTimer(searchPingInterval * time.Second)
		defer timeout.Stop()
		for {
			var err error
			var infoBytes []byte
			select {
			case info := <-response:
				if info == nil {
					return
				}
				infoBytes, err = json.Marshal(info)
			case <-timeout.C:
				// Send a heartbeat packet
				infoBytes = nil
			case <-ctx.Done():
				return
			}
			if err != nil {
				cancel(err)
				return
			}
			_, err = w.Write(infoBytes)
			if err == nil {
				_, err = w.Write([]byte("\n"))
			}
			if err != nil {
				cancel(err)
				return
			}
			if flusher, ok := w.(http.Flusher); ok {
				flusher.Flush()
			}
		}
	}()
	query := r.URL.Query().Get("query")

	// owner: set for what came from someone else's share (searchMounts),
	// so the result can say "de ana" like the listing does.
	emit := func(path string, f os.FileInfo, owner string) error {
		item := map[string]interface{}{
			"dir":      f.IsDir(),
			"path":     path,
			"size":     f.Size(),
			"modified": f.ModTime(),
		}
		if owner != "" {
			item["owner"] = owner
		}
		select {
		case <-ctx.Done():
		case response <- item:
		}
		return context.Cause(ctx)
	}
	err := search.Search(ctx, d.user.Fs, r.URL.Path, query, d, func(path string, f os.FileInfo) error {
		return emit(path, f, "")
	})
	// "Em todos os seus arquivos" includes what others shared with the
	// person (mounts.go): each one searched as its owner's, paths given
	// back under the mount's name.
	if err == nil && d.grant == nil && slashClean(r.URL.Path) == "/" {
		err = searchMounts(ctx, d, query, emit)
	}
	close(response)
	wg.Wait()
	if err == nil {
		err = context.Cause(ctx)
	}
	// ignore cancellation errors from user aborts
	if err != nil && !errors.Is(err, context.Canceled) {
		return http.StatusInternalServerError, err
	}

	return 0, nil
})

// searchMounts searches each item shared with d.user, with the same limits
// a request through its mount would have (applyGrant). Results are relative
// to the root, like the person's own: "Viagem 2026/roteiro.txt".
func searchMounts(ctx context.Context, d *data, query string, emit func(string, os.FileInfo, string) error) error {
	for _, m := range mountsFor(d) {
		md := *d
		if status, _ := applyGrant(&md, m.Grant.ID); status != 0 {
			continue
		}
		name := m.Name
		err := search.Search(ctx, md.user.Fs, "/", query, &md, func(rel string, f os.FileInfo) error {
			if !m.Grant.IsDir {
				// A single file is the mount itself, under its name here.
				return emit(name, f, m.OwnerName)
			}
			return emit(name+"/"+rel, f, m.OwnerName)
		})
		if err != nil {
			return err
		}
	}
	return nil
}
