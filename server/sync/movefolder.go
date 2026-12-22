package sync

import (
	"context"
	"errors"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
)

// Renaming or moving a synced folder on the web keeps it synced: Syncthing
// knows a folder by its ID, so the devices notice nothing once the server
// runs that ID at the new path. The address it leaves stays reserved
// (FormerPaths): a phone in the middle of a pass still uses it, and what it
// recreated there would read as "everything else was deleted".

// ErrFormerPath: the path is where a synced folder used to be.
var ErrFormerPath = errors.New("sync: a synced folder moved away from this path")

// moveTimeout bounds a whole move; past it the disk monitor finishes it.
const moveTimeout = 2 * time.Minute

// movedPath is where the move under way (MovingFrom → MovingTo, the item
// that was renamed) takes the folder itself.
func (f *SyncFolder) movedPath() string {
	return CleanFolderPath(f.MovingTo + "/" + strings.TrimPrefix(CleanFolderPath(f.PathRelative), f.MovingFrom))
}

// SetShareMover wires what makes the shares of a moved item follow it
// (grants.Storage.MoveSynced): this package does not know about grants.
func (s *Service) SetShareMover(fn func(ownerUserID uint, from, to string) error) {
	s.moveShares = fn
}

// ReadPaths keeps folders and shares from changing address until the
// returned func runs, for a reader that matches one against the other.
func (s *Service) ReadPaths() (done func()) {
	s.pathsMu.RLock()
	return s.pathsMu.RUnlock
}

// RefuseFormerPath returns ErrFormerPath when pathRelative (in ownerUserID's
// files) is, or is inside, an address a synced folder has moved away from.
func (s *Service) RefuseFormerPath(ownerUserID uint, pathRelative string) error {
	if s == nil {
		return nil
	}
	return s.refuseFormerPath(ownerUserID, pathRelative, "")
}

// refuseFormerPath ignores the former paths of folder exceptID, which may go
// back to one of them.
func (s *Service) refuseFormerPath(ownerUserID uint, pathRelative, exceptID string) error {
	folders, err := s.AllFolders()
	if err != nil {
		return err
	}
	at := ""
	for _, f := range folders {
		if len(f.FormerPaths) == 0 || f.ID == exceptID {
			continue
		}
		if at == "" {
			abs, err := s.resolveScopedPath(ownerUserID, pathRelative)
			if err != nil {
				return nil // not a path of theirs: the file system refuses it
			}
			at = realPath(abs)
		}
		// Moved into its own former path (/Fotos → /Album → /Fotos/2024): not
		// a former address. While it is still moving, the old one is.
		if f.MovingTo == "" {
			if now, err := s.resolveScopedPath(f.OwnerUserID, f.PathRelative); err == nil && pathWithin(at, realPath(now)) {
				continue
			}
		}
		for _, p := range f.FormerPaths {
			if former, err := s.resolveScopedPath(f.OwnerUserID, p); err == nil && pathWithin(at, realPath(former)) {
				return ErrFormerPath
			}
		}
	}
	return nil
}

// AtCurrentPath runs create, which makes a directory at pathRelative, unless
// a synced folder moved away from there. No move happens in between: checked
// before a move and run after it, create would bring the old folder back.
func (s *Service) AtCurrentPath(ownerUserID uint, pathRelative string, create func() error) error {
	if s == nil {
		return create()
	}
	defer s.ReadPaths()()
	if err := s.RefuseFormerPath(ownerUserID, pathRelative); err != nil {
		return err
	}
	return create()
}

// MovedAddress is where on disk what was at pathRelative is now, "" unless a
// synced folder took it along when it moved.
func (s *Service) MovedAddress(ownerUserID uint, pathRelative string) string {
	if s == nil {
		return ""
	}
	defer s.ReadPaths()()
	abs, err := s.resolveScopedPath(ownerUserID, pathRelative)
	if err != nil {
		return ""
	}
	folders, err := s.AllFolders()
	if err != nil {
		return ""
	}
	at := realPath(abs)
	for _, f := range folders {
		for _, p := range f.FormerPaths {
			former, err := s.resolveScopedPath(f.OwnerUserID, p)
			if err != nil || !pathWithin(at, realPath(former)) {
				continue
			}
			now, err := s.resolveScopedPath(f.OwnerUserID, f.PathRelative)
			rel, relErr := filepath.Rel(realPath(former), at)
			if err == nil && relErr == nil {
				return filepath.Join(now, rel)
			}
		}
	}
	return ""
}

// LeaveFormerPath is for what was written at pathRelative without AtCurrentPath
// (a copy can take minutes): if a synced folder moved away from there
// meanwhile, clear removes it, with no move in between, and the answer is
// ErrFormerPath.
func (s *Service) LeaveFormerPath(ownerUserID uint, pathRelative string, clear func()) error {
	if s == nil {
		return nil
	}
	defer s.ReadPaths()()
	err := s.RefuseFormerPath(ownerUserID, pathRelative)
	if errors.Is(err, ErrFormerPath) {
		clear()
	}
	return err
}

// MoveSynced renames an item of ownerUserID's files that is a synced folder,
// or has some inside, and keeps them synced. moved is false when there is
// none: the caller then moves it as any other item. rename does the rename on
// disk, and must never copy: the files keep their times, and the devices
// have nothing to transfer.
func (s *Service) MoveSynced(ctx context.Context, ownerUserID uint, from, to string, rename func() error) (moved bool, err error) {
	if s == nil {
		return false, nil
	}
	if folders, err := s.syncedUnder(ownerUserID, from); err != nil || len(folders) == 0 {
		return false, err
	}
	// The person closing the page does not stop it halfway.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), moveTimeout)
	defer cancel()
	s.createMu.Lock()
	defer s.createMu.Unlock()
	s.settleMoves()
	folders, err := s.syncedUnder(ownerUserID, from)
	if err != nil || len(folders) == 0 {
		return false, err
	}
	from, to = CleanFolderPath(from), CleanFolderPath(to)
	if err := s.checkMove(ownerUserID, folders, from, to); err != nil {
		return true, err
	}

	for _, f := range folders {
		if err = s.stopFolder(ctx, f.STFolderID); err != nil {
			break
		}
	}
	if err == nil {
		err = s.moveOnDisk(folders, from, to, rename)
	}
	for _, f := range folders {
		if f.MovingTo != "" {
			continue // still paused; the disk monitor takes it from here
		}
		abs, pathErr := s.resolveScopedPath(f.OwnerUserID, f.PathRelative)
		if pathErr == nil {
			pathErr = s.st.setFolderPath(ctx, f.STFolderID, abs, f.Paused)
		}
		if pathErr != nil {
			log.Printf("sync: running %s at %q, the disk monitor will retry: %v", f.STFolderID, f.PathRelative, pathErr)
		}
		if err == nil {
			s.audit(ownerUserID, AuditFolderMove, folderTarget(f), from+" → "+to)
		}
	}
	if errors.Is(err, syscall.EXDEV) || errors.Is(err, syscall.EBUSY) {
		// Another disk, or the folder is itself where a disk is mounted.
		err = fmt.Errorf("%w: %w", ErrHoldsSyncedFolder, err)
	}
	return true, err
}

// checkMove refuses the moves that would not leave every folder synced.
func (s *Service) checkMove(ownerUserID uint, folders []*SyncFolder, from, to string) error {
	refuse := func(why string) error { return fmt.Errorf("%w: %s", ErrHoldsSyncedFolder, why) }
	fromAbs, err := s.resolveScopedPath(ownerUserID, from)
	if err != nil {
		return err
	}
	toAbs, err := s.resolveScopedPath(ownerUserID, to)
	if err != nil {
		return err
	}
	src, err := os.Lstat(fromAbs)
	if err != nil {
		return err
	}
	// The same file is a change of case on a disk that ignores it.
	if dst, err := os.Lstat(toAbs); err == nil && !os.SameFile(src, dst) {
		return refuse("the destination exists")
	}
	moving := map[string]bool{}
	for _, f := range folders {
		moving[f.ID] = true
	}
	if err := s.checkOverlap(toAbs, moving); errors.Is(err, ErrFolderOverlap) {
		return refuse("the destination overlaps another synced folder")
	} else if err != nil {
		return err
	}
	for _, f := range folders {
		if f.OwnerUserID != ownerUserID {
			return refuse("it belongs to another account")
		}
		if !pathWithin(CleanFolderPath(f.PathRelative), from) {
			return refuse("it is reached through a link")
		}
		abs, err := s.resolveScopedPath(f.OwnerUserID, f.PathRelative)
		if err != nil {
			return err
		}
		// The marker is also what tells an interrupted move which side the
		// folder is on.
		if f.MovingTo != "" || !FolderMarkerPresent(abs) {
			return refuse("its disk is missing")
		}
		dst := to + strings.TrimPrefix(CleanFolderPath(f.PathRelative), from)
		if err := s.refuseFormerPath(ownerUserID, dst, f.ID); err != nil {
			return err
		}
	}
	return nil
}

// stopFolder pauses a folder in Syncthing and returns once it has stopped. A
// folder in the middle of a big file answers late, with the config already
// saying paused: only a request that succeeds means nothing runs any more.
func (s *Service) stopFolder(ctx context.Context, stFolderID string) (err error) {
	for range 3 {
		if err = s.st.pauseFolder(ctx, stFolderID, true); err == nil || ctx.Err() != nil {
			break
		}
	}
	return err
}

// moveOnDisk writes down the intent, renames, and settles the records on the
// side the folders ended up on, whatever went wrong.
func (s *Service) moveOnDisk(folders []*SyncFolder, from, to string, rename func() error) error {
	s.pathsMu.Lock()
	defer s.pathsMu.Unlock()
	var err error
	for _, f := range folders {
		err = s.storage.ForUser(f.OwnerUserID).UpdateFolder(f, func(f *SyncFolder) {
			f.MovingFrom, f.MovingTo = from, to
			f.FormerPaths = append(f.FormerPaths, CleanFolderPath(f.PathRelative))
		})
		if err != nil {
			break
		}
	}
	if err == nil {
		err = rename()
	}
	for _, f := range folders {
		err = errors.Join(err, s.settleMove(f))
	}
	return err
}

// settleMoves finishes or undoes the moves a crash (or a disk error) left
// halfway. The caller holds createMu.
func (s *Service) settleMoves() {
	folders, err := s.AllFolders()
	if err != nil {
		log.Printf("sync: looking for interrupted moves: %v", err)
		return
	}
	for _, f := range folders {
		if f.MovingTo == "" {
			continue
		}
		s.pathsMu.Lock()
		err := s.settleMove(f)
		s.pathsMu.Unlock()
		if err != nil {
			log.Printf("sync: settling the move of %s to %s: %v", f.STFolderID, f.MovingTo, err)
		}
	}
}

// settleMove makes the record say where the folder is: at the new path if
// the rename happened, else at the old one. With neither in sight (disk
// unmounted) it stays as it is. The caller holds pathsMu.
func (s *Service) settleMove(f *SyncFolder) error {
	if f.MovingTo == "" {
		return nil
	}
	now := ""
	for _, p := range []string{f.movedPath(), CleanFolderPath(f.PathRelative)} {
		if abs, err := s.resolveScopedPath(f.OwnerUserID, p); err == nil && FolderMarkerPresent(abs) {
			now = p
			break
		}
	}
	if now == "" {
		return errors.New("the folder is at neither path")
	}
	// Before the record forgets there was a move, or a crash in between
	// would leave the shares behind. Running it twice changes nothing.
	if now == f.movedPath() && s.moveShares != nil {
		if err := s.moveShares(f.OwnerUserID, f.MovingFrom, f.MovingTo); err != nil {
			return fmt.Errorf("moving its shares: %w", err)
		}
	}
	return s.storage.ForUser(f.OwnerUserID).UpdateFolder(f, func(f *SyncFolder) {
		if now != CleanFolderPath(f.PathRelative) {
			f.PathRelative = now
		}
		f.MovingFrom, f.MovingTo = "", ""
		f.FormerPaths = slices.DeleteFunc(f.FormerPaths, func(p string) bool { return p == now })
	})
}

// matchSyncthing makes Syncthing run a folder where the record says, when a
// move stopped before telling it. Only a path the folder moved away from is
// corrected: any other difference is not from a move, and pointing a folder
// at files that are not its own would mix the two.
func (s *Service) matchSyncthing(ctx context.Context, f *SyncFolder, absPath string, cfg stFolderPlace) error {
	want := cfg.Path
	for _, p := range f.FormerPaths {
		if former, err := s.resolveScopedPath(f.OwnerUserID, p); err == nil && filepath.Clean(cfg.Path) == former {
			want = absPath
		}
	}
	if cfg.Path == "" || (want == cfg.Path && cfg.Paused == f.Paused) {
		return nil
	}
	return s.st.setFolderPath(ctx, f.STFolderID, want, f.Paused)
}
