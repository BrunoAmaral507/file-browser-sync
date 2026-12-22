package fbhttp

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"strconv"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/files"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/spf13/afero"
)

// maxPatchDrainBytes bounds how much of a rejected PATCH body is discarded to
// keep the connection reusable. It comfortably covers a default-sized chunk;
// beyond that the body is not worth reading just to throw away.
const maxPatchDrainBytes = 32 << 20 // 32MB

// drainRequestBody discards what the client already put on the wire for a
// request the handler answered without reading. net/http only drains 256KiB on
// its own before giving up and closing the connection, and a connection closed
// while the client is still streaming a chunk reaches the browser as a transport
// error instead of the status we replied with. The client then cannot tell a
// conflict from a network fault, retries blindly, and the upload stalls.
func drainRequestBody(r *http.Request) {
	if r.Body == nil {
		return
	}
	_, _ = io.Copy(io.Discard, io.LimitReader(r.Body, maxPatchDrainBytes))
}

// uploadTempPath is where an upload's bytes go until the last one arrives;
// then it is renamed over the real name (tusPatchUpload). Hidden from
// listings and search, and never synced: Syncthing ignores names starting
// with ".syncthing." (lib/fs/tempname.go), and ".fbupload" keeps it apart
// from Syncthing's own temp file for the same name. Until then the real
// name is untouched: an interrupted upload never shows (or syncs) a half
// file, and one replacing a file never empties the original.
func uploadTempPath(p string) string {
	dir, base := path.Split(p)
	if len(base) > 120 {
		sum := sha256.Sum256([]byte(base))
		base = hex.EncodeToString(sum[:16])
	}
	return dir + ".syncthing." + base + ".fbupload.tmp"
}

// removeMovedTemp removes a temp file that a synced folder took along when it
// was renamed during the upload: nobody would, until the server restarts.
// mine (nil: always) tells it from a new upload of the same file there.
func removeMovedTemp(d *data, syncService *fbsync.Service, tmpPath string, mine func(now string) bool) {
	if now := syncService.MovedAddress(d.user.ID, d.scopePath(tmpPath)); now != "" && (mine == nil || mine(now)) {
		_ = os.Remove(now)
	}
}

// SweepStaleUploads removes what uploads left under root when the server last
// stopped: nothing in memory knows them any more, so none can be continued.
func SweepStaleUploads(root string) {
	started := time.Now()
	_ = filepath.WalkDir(root, func(p string, e fs.DirEntry, err error) error {
		if err != nil {
			return nil // unreadable: leave it
		}
		if e.IsDir() {
			if e.Name() == files.VersionsDir {
				return filepath.SkipDir
			}
			return nil
		}
		if !quota.IsUploadTemp(e.Name()) {
			return nil
		}
		if info, err := e.Info(); err == nil && info.Mode().IsRegular() && info.ModTime().Before(started) {
			_ = os.Remove(p)
		}
		return nil
	})
}

// uploadCacheKey is the key an upload is tracked under: the host path of
// its temp file, the same thing files.FileInfo.RealPath returns — so a
// caller that has not built a FileInfo yet (tusPostHandler, before it
// creates the file) still looks the upload up the same way.
func uploadCacheKey(d *data, tmpPath string) string {
	if realPathFs, ok := d.user.Fs.(interface {
		RealPath(name string) (string, error)
	}); ok {
		if real, err := realPathFs.RealPath(tmpPath); err == nil {
			return real
		}
	}
	return tmpPath
}

// statUpload finds the unfinished upload at tmpPath. Straight from the
// filesystem: the caller checked the real name already, and the temp name is
// ours — "hide dotfiles" or a one-file share would refuse it.
func statUpload(d *data, tmpPath string) (key string, size int64, err error) {
	info, err := d.user.Fs.Stat(tmpPath)
	if err != nil {
		return "", 0, err
	}
	return uploadCacheKey(d, tmpPath), info.Size(), nil
}

// finishUpload gives a complete upload its real name. A file it replaces
// becomes an old version first (fail-safe: if that cannot be done, nothing is
// replaced and the upload stays put).
func finishUpload(d *data, syncService *fbsync.Service, tmpPath, dst string) (int, error) {
	if existing, err := d.user.Fs.Stat(dst); err == nil && !existing.IsDir() {
		if err := syncService.ArchiveBeforeWrite(d.user.ID, d.scopePath(dst), false); err != nil {
			return errToStatus(err), err
		}
	}
	if err := d.user.Fs.Rename(tmpPath, dst); err != nil {
		return http.StatusInternalServerError, fmt.Errorf("could not finish upload: %w", err)
	}
	quota.Invalidate(d.user.ID)
	_ = d.RunHook(func() error { return nil }, "upload", dst, "", d.user)
	return 0, nil
}

// keepUploadActive periodically touches the cache entry to prevent eviction during transfer
func keepUploadActive(cache UploadCache, filePath string) func() {
	stop := make(chan bool)

	go func() {
		ticker := time.NewTicker(2 * time.Second)
		defer ticker.Stop()

		for {
			select {
			case <-stop:
				return
			case <-ticker.C:
				cache.Touch(filePath)
			}
		}
	}()

	return func() {
		close(stop)
	}
}

func tusPostHandler(cache UploadCache, syncService *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if !d.user.Perm.Create || !d.Check(r.URL.Path) {
			return http.StatusForbidden, nil
		}

		// Parsed and enforced before anything touches the filesystem: rejecting
		// an over-quota upload at session creation avoids opening/truncating the
		// destination file only to abort once bytes start arriving.
		uploadLength, err := getUploadLength(r)
		if err != nil || uploadLength < 0 {
			return http.StatusBadRequest, fmt.Errorf("invalid upload length: %w", err)
		}
		tmpPath := uploadTempPath(r.URL.Path)
		key := uploadCacheKey(d, tmpPath)
		unlock, err := tusLocks.lock(r.Context(), key)
		if err != nil {
			return http.StatusRequestTimeout, err
		}
		defer unlock()
		uploadID, chosen, err := newUploadID(r)
		if err != nil {
			return http.StatusInternalServerError, err
		}

		file, err := files.NewFileInfo(&files.FileOptions{
			Fs:         d.user.Fs,
			Path:       r.URL.Path,
			Modify:     d.user.Perm.Modify,
			Expand:     false,
			ReadHeader: d.server.TypeDetectionByHeader,
			Checker:    d,
		})
		if err != nil && !errors.Is(err, afero.ErrFileNotFound) {
			return errToStatus(err), err
		}

		// if file exists
		if file != nil {
			if file.IsDir {
				return http.StatusBadRequest, fmt.Errorf("cannot upload to a directory %s", file.RealPath())
			}

			// Existing files will remain untouched unless explicitly instructed to override
			if r.URL.Query().Get("override") != "true" {
				return http.StatusConflict, nil
			}

			// Permission for overwriting the file
			if !d.user.Perm.Modify {
				return http.StatusForbidden, nil
			}
			// The file it replaces is archived (and replaced) only once the
			// whole upload is here — finishUpload.
		}

		// Starting the same upload again (the client restarted, the page was
		// reloaded) replaces the first attempt: its reservation goes back
		// before the new one is asked for, or re-sending a file was refused
		// for lack of the very space it was already counted as using.
		if prev, err := cache.GetLength(key); err == nil {
			quota.ReleaseReservation(d.user.ID, prev)
			cache.Complete(key)
			_ = d.user.Fs.Remove(tmpPath)
		}
		release, quotaErr := quota.CheckBeforeWrite(d.user.ID, d.user.Fs, d.user.QuotaBytes, uploadLength)
		if quotaErr != nil {
			return http.StatusInsufficientStorage, quotaErr
		}
		// Once registered, the reservation outlives this request: it is given
		// back where the upload ends (the last PATCH, DELETE, or expiry).
		// Every way out before that gives it back here.
		registered := false
		defer func() {
			if !registered {
				release()
			}
		}()

		err = syncService.AtCurrentPath(d.user.ID, d.scopePath(r.URL.Path), func() error {
			return d.user.Fs.MkdirAll(path.Dir(r.URL.Path), d.settings.DirMode)
		})
		if err != nil {
			return errToStatus(err), err
		}
		// A leftover may still be written to by the upload that left it.
		_ = d.user.Fs.Remove(tmpPath)
		openFile, err := d.user.Fs.OpenFile(tmpPath, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, d.settings.FileMode)
		if err != nil {
			return errToStatus(err), err
		}
		if err := openFile.Close(); err != nil {
			return errToStatus(err), err
		}

		// Relative to the address asked: inside a share, r.URL.Path is the
		// owner's and would point at another file.
		w.Header().Set("Location", "?"+uploadIDParam+"="+uploadID)
		// Nothing more will come for an empty file: the client sends no PATCH.
		if uploadLength == 0 {
			if status, err := finishUpload(d, syncService, tmpPath, r.URL.Path); err != nil {
				_ = d.user.Fs.Remove(tmpPath)
				return status, err
			}
			return http.StatusCreated, nil
		}

		// Enables the user to utilize the PATCH endpoint for uploading file data.
		// The removal callback deletes an abandoned upload through the user's
		// scoped filesystem, so eviction cannot follow a symlink out of scope.
		uploadPath := tmpPath
		userID := d.user.ID
		ttl := uploadCacheTTL
		if chosen {
			ttl = uploadKeyedTTL
		}
		registered = true
		cache.Register(key, uploadLength, uploadID, ttl, func() error {
			// Mirrors quota.CheckBeforeWrite's reservation above: an
			// abandoned upload never gets a normal completion (tusPatchUpload
			// / tusDeleteHandler), so its reserved bytes would otherwise
			// stay counted against the user's quota forever once this TTL
			// eviction fires.
			quota.ReleaseReservation(userID, uploadLength)
			err := d.user.Fs.Remove(uploadPath)
			if err != nil {
				removeMovedTemp(d, syncService, uploadPath, func(now string) bool {
					_, busy := cache.GetLength(now)
					return busy != nil
				})
			}
			return err
		})

		return http.StatusCreated, nil
	})
}

func tusHeadHandler(cache UploadCache) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		w.Header().Set("Cache-Control", "no-store")
		if !d.user.Perm.Create || !d.Check(r.URL.Path) {
			return http.StatusForbidden, nil
		}

		tmpPath := uploadTempPath(r.URL.Path)
		unlock, err := tusLocks.lock(r.Context(), uploadCacheKey(d, tmpPath))
		if err != nil {
			return http.StatusRequestTimeout, err
		}
		defer unlock()

		key, size, err := statUpload(d, tmpPath)
		if err != nil {
			return errToStatus(err), err
		}

		uploadLength, err := cache.GetLength(key)
		if err != nil {
			return http.StatusNotFound, err
		}

		if otherUpload(r, cache, key) {
			return http.StatusLocked, nil
		}

		w.Header().Set("Upload-Key", cache.GetID(key))
		w.Header().Set("Upload-Offset", strconv.FormatInt(size, 10))
		w.Header().Set("Upload-Length", strconv.FormatInt(uploadLength, 10))

		return http.StatusOK, nil
	})
}

func tusPatchHandler(cache UploadCache, syncService *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		status, err := tusPatchUpload(w, r, d, cache, syncService)
		// A rejected chunk is still a chunk the client is streaming: read what is
		// left of it so the answer reaches the client on a connection that stays
		// usable, instead of being lost to a reset.
		if status >= 400 {
			drainRequestBody(r)
		}
		return status, err
	})
}

func tusPatchUpload(w http.ResponseWriter, r *http.Request, d *data, cache UploadCache, syncService *fbsync.Service) (int, error) {
	if !d.user.Perm.Create || !d.Check(r.URL.Path) {
		return http.StatusForbidden, nil
	}
	if r.Header.Get("Content-Type") != "application/offset+octet-stream" {
		return http.StatusUnsupportedMediaType, nil
	}

	uploadOffset, err := getUploadOffset(r)
	if err != nil {
		return http.StatusBadRequest, fmt.Errorf("invalid upload offset")
	}

	tmpPath := uploadTempPath(r.URL.Path)
	unlock, err := tusLocks.lock(r.Context(), uploadCacheKey(d, tmpPath))
	if err != nil {
		return http.StatusRequestTimeout, err
	}
	defer unlock()
	key, size, err := statUpload(d, tmpPath)

	switch {
	case errors.Is(err, os.ErrNotExist):
		return http.StatusNotFound, nil
	case err != nil:
		return errToStatus(err), err
	}

	uploadLength, err := cache.GetLength(key)
	if err != nil {
		return http.StatusNotFound, err
	}

	if otherUpload(r, cache, key) {
		return http.StatusLocked, nil
	}

	if uploadOffset > uploadLength {
		return http.StatusBadRequest, fmt.Errorf("upload offset %d exceeds declared length %d", uploadOffset, uploadLength)
	}

	// Prevent the upload from being evicted during the transfer
	stop := keepUploadActive(cache, key)
	defer stop()

	if size != uploadOffset {
		return http.StatusConflict, fmt.Errorf(
			"%s file size doesn't match the provided offset: %d",
			key,
			uploadOffset,
		)
	}

	openFile, err := d.user.Fs.OpenFile(tmpPath, os.O_WRONLY|os.O_APPEND, d.settings.FileMode)
	if err != nil {
		return http.StatusInternalServerError, fmt.Errorf("could not open file: %w", err)
	}
	defer openFile.Close()

	_, err = openFile.Seek(uploadOffset, 0)
	if err != nil {
		return http.StatusInternalServerError, fmt.Errorf("could not seek file: %w", err)
	}

	// The server closes the request body once the handler returns; closing it
	// here would run before the caller gets to drain a rejected chunk, so every
	// status raised below this point would still cost the connection.
	//
	// Enforce the declared Upload-Length: never write more than the bytes
	// still expected for this upload. Reading one byte past the remainder
	// lets an over-length body be detected and rejected. Without this bound a
	// PATCH could stream arbitrary data to disk regardless of the length the
	// client declared when the upload was created.
	remaining := uploadLength - uploadOffset
	body := idleReader{r.Body, http.NewResponseController(w)}
	bytesWritten, err := io.Copy(openFile, io.LimitReader(body, remaining+1))
	_ = body.rc.SetReadDeadline(time.Time{})
	if err != nil {
		return http.StatusInternalServerError, fmt.Errorf("could not write to file: %w", err)
	}
	if bytesWritten > remaining {
		// The client sent more than it declared; roll this chunk back so the
		// file stays consistent with the tracked offset, and reject it.
		if truncErr := openFile.Truncate(uploadOffset); truncErr != nil {
			return http.StatusInternalServerError, fmt.Errorf("could not truncate file: %w", truncErr)
		}
		return http.StatusRequestEntityTooLarge, fmt.Errorf("upload exceeds declared length of %d bytes", uploadLength)
	}

	// Sync the file to ensure all data is written to storage
	// to prevent file corruption.
	if err := openFile.Sync(); err != nil {
		return http.StatusInternalServerError, fmt.Errorf("could not sync file: %w", err)
	}

	// The folder was renamed meanwhile, with this upload in it: it cannot go
	// on from either address.
	if err := syncService.RefuseFormerPath(d.user.ID, d.scopePath(r.URL.Path)); err != nil {
		if written, statErr := openFile.Stat(); statErr == nil {
			removeMovedTemp(d, syncService, tmpPath, func(now string) bool {
				there, err := os.Lstat(now)
				return err == nil && os.SameFile(written, there)
			})
		}
		cache.Complete(key)
		quota.ReleaseReservation(d.user.ID, uploadLength)
		return errToStatus(err), err
	}

	newOffset := uploadOffset + bytesWritten
	w.Header().Set("Upload-Offset", strconv.FormatInt(newOffset, 10))

	if newOffset >= uploadLength {
		// Everything is here: only now does the real name change.
		_ = openFile.Close()
		if status, err := finishUpload(d, syncService, tmpPath, r.URL.Path); err != nil {
			return status, err
		}
		cache.Complete(key)
		quota.ReleaseReservation(d.user.ID, uploadLength)
	}

	return http.StatusNoContent, nil
}

func tusDeleteHandler(cache UploadCache) handleFunc {
	return withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
		// Cancelling one's own unfinished upload is not deleting a file.
		if r.URL.Path == "/" || !d.user.Perm.Create || !d.Check(r.URL.Path) {
			return http.StatusForbidden, nil
		}

		tmpPath := uploadTempPath(r.URL.Path)
		unlock, err := tusLocks.lock(r.Context(), uploadCacheKey(d, tmpPath))
		if err != nil {
			return http.StatusRequestTimeout, err
		}
		defer unlock()
		key, _, err := statUpload(d, tmpPath)
		if err != nil {
			return errToStatus(err), err
		}
		if otherUpload(r, cache, key) {
			return http.StatusLocked, nil
		}

		uploadLength, err := cache.GetLength(key)
		if err != nil {
			return http.StatusNotFound, err
		}

		// Only the unfinished upload goes; the real file was never touched.
		err = d.user.Fs.Remove(tmpPath)
		if err != nil {
			return errToStatus(err), err
		}

		cache.Complete(key)
		quota.ReleaseReservation(d.user.ID, uploadLength)
		quota.Invalidate(d.user.ID)

		return http.StatusNoContent, nil
	})
}

func getUploadLength(r *http.Request) (int64, error) {
	uploadOffset, err := strconv.ParseInt(r.Header.Get("Upload-Length"), 10, 64)
	if err != nil {
		return 0, fmt.Errorf("invalid upload length: %w", err)
	}
	return uploadOffset, nil
}

func getUploadOffset(r *http.Request) (int64, error) {
	uploadOffset, err := strconv.ParseInt(r.Header.Get("Upload-Offset"), 10, 64)
	if err != nil {
		return 0, fmt.Errorf("invalid upload offset: %w", err)
	}
	return uploadOffset, nil
}
