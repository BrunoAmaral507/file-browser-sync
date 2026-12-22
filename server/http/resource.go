package fbhttp

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"strings"
	"time"

	fberrors "github.com/brunoamaral507/file-browser-sync/server/errors"
	"github.com/brunoamaral507/file-browser-sync/server/files"
	"github.com/brunoamaral507/file-browser-sync/server/fileutils"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/shirou/gopsutil/v4/disk"
	"github.com/spf13/afero"
)

var resourceGetHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	file, err := files.NewFileInfo(&files.FileOptions{
		Fs:         d.user.Fs,
		Path:       r.URL.Path,
		Modify:     d.user.Perm.Modify,
		Expand:     true,
		ReadHeader: d.server.TypeDetectionByHeader,
		Checker:    d,
		Content:    d.user.Perm.Download,
	})
	if err != nil {
		return errToStatus(err), err
	}

	// Paths sent back are the person's own ("/Viagem 2026/x"), not the
	// share's inner ones; and the root of their files lists the mounts.
	file.Path = d.userPath(file.Path)
	// Inside someone else's item: say whose and the mode, so the web shows
	// only what may be done here.
	if d.grant != nil && d.mountPrefix != "" {
		file.Shared = &files.SharedMark{Owner: d.user.Username, Mode: d.grant.Mode}
	}
	if file.Listing != nil {
		for _, item := range file.Items {
			item.Path = d.userPath(item.Path)
		}
		if d.grant == nil && slashClean(r.URL.Path) == "/" {
			addMounts(d, file)
		}
	}

	encoding := r.Header.Get("X-Encoding")
	if file.IsDir {
		file.Sorting = d.user.Sorting
		file.ApplySort()
		return renderJSON(w, r, file)
	} else if encoding == "true" {
		if !d.user.Perm.Download {
			return http.StatusAccepted, nil
		}
		if file.Type != "text" {
			return renderJSON(w, r, file)
		}

		f, err := d.user.Fs.Open(r.URL.Path)
		if err != nil {
			return errToStatus(err), err
		}
		defer f.Close()

		data, err := io.ReadAll(f)
		if err != nil {
			return http.StatusInternalServerError, err
		}

		w.Header().Set("Content-Type", "application/octet-stream")
		w.WriteHeader(http.StatusOK)
		_, err = w.Write(data)
		return 0, err
	}

	if checksum := r.URL.Query().Get("checksum"); checksum != "" {
		if !d.user.Perm.Download {
			return http.StatusAccepted, nil
		}

		err := file.Checksum(checksum)
		if errors.Is(err, fberrors.ErrInvalidOption) {
			return http.StatusBadRequest, nil
		} else if err != nil {
			return http.StatusInternalServerError, err
		}

		// do not waste bandwidth if we just want the checksum
		file.Content = ""
	}

	return renderJSON(w, r, file)
})

func resourceDeleteHandler(fileCache FileCache, syncService *fbsync.Service) handleFunc {
	return withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if r.URL.Path == "/" || !d.user.Perm.Delete {
			return http.StatusForbidden, nil
		}

		file, err := files.NewFileInfo(&files.FileOptions{
			Fs:         d.user.Fs,
			Path:       r.URL.Path,
			Modify:     d.user.Perm.Modify,
			Expand:     false,
			ReadHeader: d.server.TypeDetectionByHeader,
			Checker:    d,
		})
		if err != nil {
			return errToStatus(err), err
		}

		if err = checkDescendants(d, r.URL.Path, ""); err != nil {
			return errToStatus(err), err
		}

		// delete thumbnails
		err = delThumbs(r.Context(), fileCache, file)
		if err != nil {
			return errToStatus(err), err
		}

		// Kept in the Lixeira first, synced folder or not (hometrash.go).
		// Always: emptying it is a separate, deliberate step (Lixeira page),
		// so one mistaken click never loses a file for good.
		if err = syncService.TrashBeforeDelete(d.user.ID, d.scopePath(r.URL.Path), file.IsDir); err != nil {
			return errToStatus(err), err
		}

		err = d.RunHook(func() error {
			return d.user.Fs.RemoveAll(r.URL.Path)
		}, "delete", r.URL.Path, "", d.user)

		if err != nil {
			return errToStatus(err), err
		}
		quota.Invalidate(d.user.ID)

		err = d.store.Share.DeleteWithPathPrefix(d.scopePath(file.Path), d.user.ID)
		if err != nil {
			log.Printf("WARNING: Error(s) occurred while deleting associated shares with file: %s", err)
		}
		// What was shared with people goes with the item.
		err = d.store.Grants.DeleteUnder(d.user.ID, d.scopePath(file.Path))
		if err != nil {
			log.Printf("WARNING: Error(s) occurred while deleting associated shares with file: %s", err)
		}

		return http.StatusNoContent, nil
	})
}

func resourcePostHandler(fileCache FileCache, syncService *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if !d.user.Perm.Create || !d.Check(r.URL.Path) {
			return http.StatusForbidden, nil
		}

		// Directories creation on POST.
		if strings.HasSuffix(r.URL.Path, "/") {
			err := d.RunHook(func() error {
				return syncService.AtCurrentPath(d.user.ID, d.scopePath(r.URL.Path), func() error {
					return d.user.Fs.MkdirAll(r.URL.Path, d.settings.DirMode)
				})
			}, "upload", r.URL.Path, "", d.user)
			return errToStatus(err), err
		}

		file, err := files.NewFileInfo(&files.FileOptions{
			Fs:         d.user.Fs,
			Path:       r.URL.Path,
			Modify:     d.user.Perm.Modify,
			Expand:     false,
			ReadHeader: d.server.TypeDetectionByHeader,
			Checker:    d,
		})
		if lengthRequired(r, d) {
			return http.StatusLengthRequired, nil
		}
		// Net new bytes this write adds: an overwrite frees the replaced
		// file's own size first, so re-saving a same-size file at quota
		// doesn't get rejected for space it already occupies.
		incomingBytes := r.ContentLength
		keepsVersion := false
		replacing := err == nil
		if replacing {
			// A file never takes a folder's place.
			if file.IsDir {
				return http.StatusConflict, nil
			}
			if r.URL.Query().Get("override") != "true" {
				return http.StatusConflict, nil
			}

			// Permission for overwriting the file
			if !d.user.Perm.Modify {
				return http.StatusForbidden, nil
			}

			// The replaced file frees its space — unless it is kept as an
			// old version that counts in the quota: then the whole new
			// file needs room (the old content stays, as a version).
			keepsVersion = syncService.KeepsVersionInQuota(d.user.ID, d.scopePath(r.URL.Path))
			if !keepsVersion {
				incomingBytes -= file.Size
			}

			err = delThumbs(r.Context(), fileCache, file)
			if err != nil {
				return errToStatus(err), err
			}
		}
		releaseQuota, quotaErr := quota.CheckBeforeWrite(d.user.ID, d.user.Fs, d.user.QuotaBytes, incomingBytes)
		if quotaErr != nil {
			if keepsVersion {
				quotaErr = quota.MarkVersion(quotaErr)
			}
			return http.StatusInsufficientStorage, quotaErr
		}
		defer releaseQuota()

		err = d.RunHook(func() error {
			info, writeErr := writeFile(d, syncService, r.URL.Path, r.Body)
			if writeErr != nil {
				return writeErr
			}

			etag := fmt.Sprintf(`"%x%x"`, info.ModTime().UnixNano(), info.Size())
			w.Header().Set("ETag", etag)
			return nil
		}, "upload", r.URL.Path, "", d.user)

		quota.Invalidate(d.user.ID)

		return errToStatus(err), err
	})
}

// lengthRequired: without a length a write cannot be checked against the
// quota before it starts.
func lengthRequired(r *http.Request, d *data) bool {
	return r.ContentLength < 0 && d.user.QuotaBytes > 0
}

func resourcePutHandler(syncService *fbsync.Service) handleFunc {
	return withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
		if !d.user.Perm.Modify || !d.Check(r.URL.Path) {
			return http.StatusForbidden, nil
		}

		// Only allow PUT for files.
		if strings.HasSuffix(r.URL.Path, "/") {
			return http.StatusMethodNotAllowed, nil
		}

		existingFile, err := files.NewFileInfo(&files.FileOptions{
			Fs:         d.user.Fs,
			Path:       r.URL.Path,
			Modify:     d.user.Perm.Modify,
			Expand:     false,
			ReadHeader: false,
			Checker:    d,
		})
		if err != nil {
			return errToStatus(err), err
		}
		if existingFile.IsDir {
			return http.StatusConflict, nil
		}
		if lengthRequired(r, d) {
			return http.StatusLengthRequired, nil
		}

		// Net new bytes: an overwrite frees the replaced file's own size
		// first — unless that content is kept as an old version counted in
		// the quota, which leaves the whole new file to find room for.
		incoming := r.ContentLength - existingFile.Size
		keepsVersion := syncService.KeepsVersionInQuota(d.user.ID, d.scopePath(r.URL.Path))
		if keepsVersion {
			incoming = r.ContentLength
		}
		releaseQuota, quotaErr := quota.CheckBeforeWrite(d.user.ID, d.user.Fs, d.user.QuotaBytes, incoming)
		if quotaErr != nil {
			if keepsVersion {
				quotaErr = quota.MarkVersion(quotaErr)
			}
			return http.StatusInsufficientStorage, quotaErr
		}
		defer releaseQuota()

		err = d.RunHook(func() error {
			info, writeErr := writeFile(d, syncService, r.URL.Path, r.Body)
			if writeErr != nil {
				return writeErr
			}

			etag := fmt.Sprintf(`"%x%x"`, info.ModTime().UnixNano(), info.Size())
			w.Header().Set("ETag", etag)
			return nil
		}, "save", r.URL.Path, "", d.user)

		if err == nil {
			quota.Invalidate(d.user.ID)
		}

		return errToStatus(err), err
	})
}

func resourcePatchHandler(fileCache FileCache, syncService *fbsync.Service) handleFunc {
	return withUser(func(_ http.ResponseWriter, r *http.Request, d *data) (int, error) {
		src := r.URL.Path
		dst := r.URL.Query().Get("destination")
		action := r.URL.Query().Get("action")
		dst, err := url.QueryUnescape(dst)
		dst = slashClean(dst)
		src = slashClean(src)
		// The destination is a path in the person's own namespace: in the
		// same place as the source (their files, or the same share) it is
		// handled here as always; between their files and a share — or two
		// shares — it is a copy across (crossPatch).
		if d.grant != nil && d.mountPrefix == "" {
			// Reached through /api/shared/{grant}/…: dst is already a path
			// inside that share, as before mounts.
		} else if target, inner, status, terr := patchTarget(d, dst); status != 0 || terr != nil {
			return status, terr
		} else if target != nil {
			return crossPatch(r, d, src, target, inner, action, syncService)
		} else if d.mountPrefix != "" {
			dst = inner
		}
		if !d.Check(src) || !d.Check(dst) {
			return http.StatusForbidden, nil
		}
		// The shared item itself stays where its owner put it.
		if d.grant != nil && src == "/" {
			return http.StatusForbidden, nil
		}
		if err != nil {
			return errToStatus(err), err
		}
		if dst == "/" || src == "/" {
			return http.StatusForbidden, nil
		}

		err = checkParent(src, dst)
		if err != nil {
			return http.StatusBadRequest, err
		}

		srcInfo, _ := d.user.Fs.Stat(src)
		dstInfo, _ := d.user.Fs.Stat(dst)
		same := os.SameFile(srcInfo, dstInfo)

		if action != "rename" || !same {
			override := r.URL.Query().Get("override") == "true"
			rename := r.URL.Query().Get("rename") == "true"
			if !override && !rename {
				if _, err = d.user.Fs.Stat(dst); err == nil {
					return http.StatusConflict, nil
				}
			}
			if rename {
				dst = addVersionSuffix(dst, d.user.Fs)
			}

			if override && !d.user.Perm.Modify {
				return http.StatusForbidden, nil
			}
		}

		if err = checkDescendants(d, src, dst); err != nil {
			return errToStatus(err), err
		}

		d.touched = append(d.touched, d.at(dst))
		err = d.RunHook(func() error {
			return patchAction(r.Context(), action, src, dst, d, fileCache, syncService)
		}, action, src, dst, d.user)

		return errToStatus(err), err
	})
}

// archiveReplaced turns whatever dst already holds into old versions before
// src lands on it: dst itself when it is a file, and, when a directory is
// merged into a directory that already exists, every file inside it that the
// merge overwrites. Only the top-level destination used to be checked, so a
// recursive copy or rename replaced the files inside one by one with nothing
// archived — the one hole left in the guarantee that every destructive write
// through this API keeps the previous content (sync/versionarchive.go).
//
// Outside a synced folder ArchiveBeforeWrite is a no-op, so the walk is
// skipped there instead of stat'ing a whole tree for nothing.
func archiveReplaced(d *data, syncService *fbsync.Service, src, dst string) error {
	dstInfo, err := d.user.Fs.Stat(dst)
	if err != nil {
		return nil // nothing there to replace
	}
	if !dstInfo.IsDir() {
		return syncService.ArchiveBeforeWrite(d.user.ID, d.scopePath(dst), false)
	}
	if syncService == nil {
		return nil
	}
	if srcInfo, err := d.user.Fs.Stat(src); err != nil || !srcInfo.IsDir() {
		return nil
	}
	if folder, _, err := syncService.ResolveSyncedPath(d.user.ID, d.scopePath(dst)); err != nil || folder == nil {
		return err
	}

	srcRoot := path.Clean("/" + filepath.ToSlash(src))
	return afero.Walk(d.user.Fs, src, func(p string, info os.FileInfo, walkErr error) error {
		if walkErr != nil || info == nil {
			return walkErr
		}
		if info.IsDir() {
			// .stversions must never become a version of itself, and
			// .stfolder is the folder's marker, not content.
			if name := info.Name(); name == ".stversions" || name == ".stfolder" {
				return filepath.SkipDir
			}
			return nil
		}
		rel := strings.TrimPrefix(path.Clean("/"+filepath.ToSlash(p)), srcRoot)
		target := path.Join(dst, rel)
		if info, statErr := d.user.Fs.Stat(target); statErr != nil || info.IsDir() {
			return nil
		}
		return syncService.ArchiveBeforeWrite(d.user.ID, d.scopePath(target), false)
	})
}

// checkDescendants reports an error if the rules deny any path inside the src
// tree or, when dst is not empty, the location that tree would land on. The
// handlers only authorize the root of the operation, but copy, rename and
// delete then recurse through the whole subtree, so a rule denying a descendant
// of an allowed directory would be bypassed by operating on the parent instead.
func checkDescendants(d *data, src, dst string) error {
	return checkDescendantsAcross(d, src, d, dst)
}

// checkDescendantsAcross is checkDescendants when dst is on another side
// (target, see crossPatch), under that side's rules.
func checkDescendantsAcross(d *data, src string, target *data, dst string) error {
	if len(d.settings.Rules) == 0 && len(d.user.Rules) == 0 && len(target.user.Rules) == 0 {
		return nil
	}

	return afero.Walk(d.user.Fs, src, func(fPath string, _ os.FileInfo, err error) error {
		if err != nil {
			return err
		}

		if !d.CheckRules(fPath) {
			return fberrors.ErrPermissionDenied
		}

		if dst == "" {
			return nil
		}

		rel, err := filepath.Rel(src, fPath)
		if err != nil {
			return err
		}

		if !target.CheckRules(filepath.Join(dst, rel)) {
			return fberrors.ErrPermissionDenied
		}

		return nil
	})
}

func checkParent(src, dst string) error {
	rel, err := filepath.Rel(src, dst)
	if err != nil {
		return err
	}

	rel = filepath.ToSlash(rel)
	if !strings.HasPrefix(rel, "../") && rel != ".." && rel != "." {
		return fberrors.ErrSourceIsParent
	}

	return nil
}

func addVersionSuffix(source string, afs afero.Fs) string {
	counter := 1
	dir, name := path.Split(source)
	ext := filepath.Ext(name)
	base := strings.TrimSuffix(name, ext)

	for {
		if _, err := afs.Stat(source); err != nil {
			break
		}
		renamed := fmt.Sprintf("%s(%d)%s", base, counter, ext)
		source = path.Join(dir, renamed)
		counter++
	}

	return source
}

// writeFile puts in at dst: the bytes go to a hidden temp file (never listed
// or synced, see uploadTempPath) and only once they are all here does the
// file being replaced become an old version and the new one take its name. A
// connection lost halfway leaves the original untouched.
func writeFile(d *data, syncService *fbsync.Service, dst string, in io.Reader) (os.FileInfo, error) {
	afs := d.user.Fs
	err := syncService.AtCurrentPath(d.user.ID, d.scopePath(dst), func() error {
		return afs.MkdirAll(path.Dir(dst), d.settings.DirMode)
	})
	if err != nil {
		return nil, err
	}

	// Through a symlink the file it points to is written, as always: renaming
	// over it would put a separate file in the link's place.
	if l, ok := afs.(afero.Lstater); ok {
		if fi, _, err := l.LstatIfPossible(dst); err == nil && fi.Mode()&os.ModeSymlink != 0 {
			return writeThrough(d, syncService, dst, in)
		}
	}

	mode := d.settings.FileMode
	existing, statErr := afs.Stat(dst)
	if statErr == nil {
		mode = existing.Mode().Perm()
	}
	// Its own name each time: a tus upload to dst may be using the plain one.
	tmp := uploadTempPath(fmt.Sprintf("%s.%x", dst, time.Now().UnixNano()))
	file, err := afs.OpenFile(tmp, os.O_WRONLY|os.O_CREATE|os.O_EXCL, mode)
	if err != nil {
		return nil, err
	}
	done := false
	defer func() {
		if !done && afs.Remove(tmp) != nil {
			removeMovedTemp(d, syncService, tmp, nil)
		}
	}()

	_, err = io.Copy(file, in)
	if err == nil {
		// Ensure all data is written to storage before anything is replaced.
		err = file.Sync()
	}
	if closeErr := file.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return nil, err
	}

	if statErr == nil {
		if err := syncService.ArchiveBeforeWrite(d.user.ID, d.scopePath(dst), false); err != nil {
			return nil, err
		}
	}
	if err := afs.Rename(tmp, dst); err != nil {
		return nil, err
	}
	done = true
	return afs.Stat(dst)
}

func writeThrough(d *data, syncService *fbsync.Service, dst string, in io.Reader) (os.FileInfo, error) {
	if err := syncService.ArchiveBeforeWrite(d.user.ID, d.scopePath(dst), false); err != nil {
		return nil, err
	}
	file, err := d.user.Fs.OpenFile(dst, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, d.settings.FileMode)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	if _, err := io.Copy(file, in); err != nil {
		return nil, err
	}
	if err := file.Sync(); err != nil {
		return nil, err
	}
	return file.Stat()
}

func delThumbs(ctx context.Context, fileCache FileCache, file *files.FileInfo) error {
	for _, previewSizeName := range PreviewSizeNames() {
		size, _ := ParsePreviewSize(previewSizeName)
		if err := fileCache.Delete(ctx, previewCacheKey(file, size)); err != nil {
			return err
		}
	}

	return nil
}

// undoCopyAtFormerPath removes a copy whose destination's synced folder was
// renamed while it ran: it brought the old folder back, incomplete, at an
// address where nothing can be deleted any more. The originals are untouched.
func undoCopyAtFormerPath(d *data, syncService *fbsync.Service, dst string) error {
	return syncService.LeaveFormerPath(d.user.ID, d.scopePath(dst), func() {
		if err := d.user.Fs.RemoveAll(dst); err != nil {
			log.Printf("WARNING: removing the copy left at %s: %v", dst, err)
		}
		// And the folders the copy made on the way there, while empty.
		for p := path.Dir(dst); syncService.RefuseFormerPath(d.user.ID, d.scopePath(p)) != nil; p = path.Dir(p) {
			if d.user.Fs.Remove(p) != nil {
				break
			}
		}
	})
}

func patchAction(ctx context.Context, action, src, dst string, d *data, fileCache FileCache, syncService *fbsync.Service) error {
	switch action {
	case "copy":
		if !d.user.Perm.Create {
			return fberrors.ErrPermissionDenied
		}
		if err := syncService.RefuseFormerPath(d.user.ID, d.scopePath(dst)); err != nil {
			return err
		}

		srcSize, err := quota.PathSize(d.user.Fs, src)
		if err != nil {
			return err
		}
		releaseQuota, err := quota.CheckBeforeWrite(d.user.ID, d.user.Fs, d.user.QuotaBytes, srcSize)
		if err != nil {
			return err
		}
		defer releaseQuota()

		// What is being replaced becomes an old version — after the quota
		// check above, never before it (see resourcePatchHandler). The
		// handler already refused an existing destination without
		// ?override=true, and ?rename=true moved dst to a free name.
		if err := archiveReplaced(d, syncService, src, dst); err != nil {
			return err
		}

		err = fileutils.Copy(d.user.Fs, src, dst, d.settings.FileMode, d.settings.DirMode, files.IsInternalName)
		if former := undoCopyAtFormerPath(d, syncService, dst); former != nil {
			return former
		}
		if err != nil {
			return err
		}
		quota.Invalidate(d.user.ID)
		return nil
	case "rename":
		if !d.user.Perm.Rename {
			return fberrors.ErrPermissionDenied
		}
		src = path.Clean("/" + src)
		dst = path.Clean("/" + dst)

		file, err := files.NewFileInfo(&files.FileOptions{
			Fs:         d.user.Fs,
			Path:       src,
			Modify:     d.user.Perm.Modify,
			Expand:     false,
			ReadHeader: false,
			Checker:    d,
		})
		if err != nil {
			return err
		}

		// delete thumbnails
		err = delThumbs(ctx, fileCache, file)
		if err != nil {
			return err
		}

		// A synced folder, or one with some inside, stays synced: its
		// records, shares and Syncthing follow it.
		moved, err := syncService.MoveSynced(ctx, d.user.ID, d.scopePath(src), d.scopePath(dst), func() error {
			return d.user.Fs.Rename(src, dst)
		})
		if moved || err != nil {
			kickSharing()
			return err
		}
		if err := syncService.RefuseFormerPath(d.user.ID, d.scopePath(dst)); err != nil {
			return err
		}

		// What is being replaced becomes an old version, only now that the
		// move is known to be allowed and its source to exist. Not when dst
		// IS src (a change of case on a case-insensitive disk).
		srcInfo, _ := d.user.Fs.Stat(src)
		if dstInfo, statErr := d.user.Fs.Stat(dst); statErr == nil && !os.SameFile(srcInfo, dstInfo) {
			if err := archiveReplaced(d, syncService, src, dst); err != nil {
				return err
			}
		}

		err = fileutils.MoveFile(d.user.Fs, src, dst, d.settings.FileMode, d.settings.DirMode, func() error {
			return undoCopyAtFormerPath(d, syncService, dst)
		})
		if err != nil {
			return err
		}
		// What was shared with people follows the item to its new place.
		if err := d.store.Grants.Move(d.user.ID, d.scopePath(src), d.scopePath(dst)); err != nil {
			log.Printf("WARNING: moving shares from %s to %s: %v", src, dst, err)
		}
		return nil
	default:
		return fmt.Errorf("unsupported action %s: %w", action, fberrors.ErrInvalidRequestParams)
	}
}

// RecursiveEntry is a single file/directory entry returned by the recursive listing endpoint.
type RecursiveEntry struct {
	Path    string    `json:"path"`
	Name    string    `json:"name"`
	Size    int64     `json:"size"`
	ModTime time.Time `json:"modified"`
	IsDir   bool      `json:"isDir"`
}

// resourceGetRecursiveHandler returns a flat list of every file and directory
// under the requested path, walking the tree recursively on the server side
// so the client only needs a single HTTP call.
var resourceGetRecursiveHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	rootPath := r.URL.Path
	if rootPath == "" {
		rootPath = "/"
	}

	// Make sure the root itself exists and is a directory.
	info, err := d.user.Fs.Stat(rootPath)
	if err != nil {
		return errToStatus(err), err
	}
	if !info.IsDir() {
		return http.StatusBadRequest, fmt.Errorf("path is not a directory")
	}

	// Streamed, not collected: a folder with hundreds of thousands of
	// files used to be built whole in memory before a single byte went
	// out. Same JSON array on the wire, written as the walk finds it.
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	enc := json.NewEncoder(w)
	first := true

	err = afero.Walk(d.user.Fs, rootPath, func(fPath string, info os.FileInfo, err error) error {
		// Walking a large tree is expensive, and every entry is stat'ed through
		// the scoped filesystem. Stop as soon as nobody is waiting for the
		// answer instead of finishing the walk for a client that has gone.
		if ctxErr := r.Context().Err(); ctxErr != nil {
			return ctxErr
		}

		if err != nil {
			return nil // skip entries we cannot read
		}

		// Skip the root directory itself.
		if fPath == rootPath {
			return nil
		}

		// Respect user rules.
		if !d.Check(fPath) {
			if info.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}

		// The array is opened on the first entry, not before the walk: a
		// client that has already hung up (checked above) must get no
		// response body at all, not a lone "[".
		open := "["
		if !first {
			open = ","
		}
		first = false
		if _, werr := io.WriteString(w, open); werr != nil {
			return werr
		}
		// Encode writes a trailing newline, which is valid whitespace
		// between array elements.
		return enc.Encode(RecursiveEntry{
			// afero.Walk joins paths with the OS separator, so on Windows fPath
			// uses backslashes. The web API contract is forward slashes, so
			// normalize it here (mirrors search/search.go).
			Path:    filepath.ToSlash(fPath),
			Name:    info.Name(),
			Size:    info.Size(),
			ModTime: info.ModTime(),
			IsDir:   info.IsDir(),
		})
	})
	if err != nil {
		// The array is already open on the wire, so there is no status
		// left to send and no valid JSON to close it with: cut the
		// response short so the client's parse fails loudly instead of
		// reading a truncated tree as a complete one.
		return 0, err
	}

	closing := "]"
	if first {
		closing = "[]"
	}
	if _, err := io.WriteString(w, closing); err != nil {
		return 0, err
	}
	return 0, nil
})

type DiskUsageResponse struct {
	Total uint64 `json:"total"`
	Used  uint64 `json:"used"`
	// Quota is true when Total is the user's quota rather than the disk's
	// size — the apps say "cota" only then.
	Quota bool `json:"quota,omitempty"`
	// Disk is true when Total/Used are the server disk's — only ever for an
	// admin. Anyone else without a quota gets their own usage and Total 0:
	// a user has no business knowing the disk's size or how full it is
	// (they don't know how many others share it), and the disk's "used"
	// was everyone's files, not theirs.
	Disk bool `json:"disk,omitempty"`
}

var diskUsage = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	file, err := files.NewFileInfo(&files.FileOptions{
		Fs:         d.user.Fs,
		Path:       r.URL.Path,
		Modify:     d.user.Perm.Modify,
		Expand:     false,
		ReadHeader: false,
		Checker:    d,
		Content:    false,
	})
	if err != nil {
		return errToStatus(err), err
	}
	fPath := file.RealPath()
	if !file.IsDir {
		return renderJSON(w, r, &DiskUsageResponse{
			Total: 0,
			Used:  0,
		})
	}

	// A user with a quota sees their own limit, not the whole external
	// disk's free space (which is shared with everyone and with Samba).
	if d.user.QuotaBytes > 0 {
		used, err := quota.Usage(d.user.ID, d.user.Fs)
		if err != nil {
			return http.StatusInternalServerError, err
		}
		return renderJSON(w, r, &DiskUsageResponse{
			Total: d.user.QuotaBytes,
			Used:  used,
			Quota: true,
		})
	}

	if !d.user.Perm.Admin {
		used, err := quota.Usage(d.user.ID, d.user.Fs)
		if err != nil {
			return http.StatusInternalServerError, err
		}
		return renderJSON(w, r, &DiskUsageResponse{Used: used})
	}

	usage, err := disk.UsageWithContext(r.Context(), fPath)
	if err != nil {
		return errToStatus(err), err
	}
	return renderJSON(w, r, &DiskUsageResponse{
		Total: usage.Total,
		Used:  usage.Used,
		Disk:  true,
	})
})
