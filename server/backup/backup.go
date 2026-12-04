// Package backup keeps copies of what the server cannot rebuild on its own:
// the database (users, synced folders, paired devices, settings, audit),
// the Syncthing sidecar's identity (cert.pem/key.pem — lose them and every
// device has to pair again) and its config, and the server's settings
// file. The files themselves live on the users' disks and are not copied;
// Syncthing's index is rebuilt from them.
//
// Each backup is one .tar.gz written atomically (temp file, then rename)
// to Dir, the newest Keep kept. The database is copied inside a read
// transaction (bolt's Tx.WriteTo), so a backup taken while the server runs
// is consistent.
package backup

import (
	"archive/tar"
	"compress/gzip"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	bolt "go.etcd.io/bbolt"
)

// File is one file to include, under Name inside the archive.
type File struct {
	Path string
	Name string
}

// Options configures a Service.
type Options struct {
	Dir      string        // where backups go (empty: backups off)
	DB       *bolt.DB      // the server database, copied consistently
	DBName   string        // its name inside the archive
	Files    []File        // other files (missing ones are skipped)
	Keep     int           // how many backups to keep (min 1)
	Interval time.Duration // how often Run takes one
}

// Status is what the admin page shows.
type Status struct {
	Dir      string    `json:"dir"`
	Last     *Info     `json:"last,omitempty"`
	LastErr  string    `json:"lastError,omitempty"`
	LastTry  time.Time `json:"lastTry,omitempty"`
	Backups  []Info    `json:"backups"`
	Interval string    `json:"interval"`
	Keep     int       `json:"keep"`
}

// Info describes one backup file.
type Info struct {
	Name    string    `json:"name"`
	Size    int64     `json:"size"`
	Created time.Time `json:"created"`
}

// Service takes backups.
type Service struct {
	opts    Options
	mu      sync.Mutex
	lastErr string
	lastTry time.Time
}

// Default is the running server's Service, nil when backups are off.
var Default *Service

const prefix = "file-browser-sync-backup-"

// New validates opts and returns a Service.
func New(opts Options) (*Service, error) {
	if opts.Dir == "" {
		return nil, errors.New("backup: no directory")
	}
	if opts.DB == nil {
		return nil, errors.New("backup: no database")
	}
	if opts.Keep < 1 {
		opts.Keep = 1
	}
	if opts.DBName == "" {
		opts.DBName = "filebrowser.db"
	}
	if err := os.MkdirAll(opts.Dir, 0o700); err != nil {
		return nil, fmt.Errorf("backup: creating %s: %w", opts.Dir, err)
	}
	return &Service{opts: opts}, nil
}

// Run takes a backup a minute after start and then every Interval, until
// stop is closed.
func (s *Service) Run(stop <-chan struct{}) {
	first := time.NewTimer(time.Minute)
	defer first.Stop()
	select {
	case <-stop:
		return
	case <-first.C:
	}
	s.logged()
	ticker := time.NewTicker(s.opts.Interval)
	defer ticker.Stop()
	for {
		select {
		case <-stop:
			return
		case <-ticker.C:
			s.logged()
		}
	}
}

func (s *Service) logged() {
	if info, err := s.Now(); err != nil {
		log.Printf("backup: %v", err)
	} else {
		log.Printf("backup: wrote %s (%d bytes)", info.Name, info.Size)
	}
}

// Now takes a backup at once and prunes old ones.
func (s *Service) Now() (Info, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.lastTry = time.Now()
	info, err := s.write()
	if err != nil {
		s.lastErr = err.Error()
		return Info{}, err
	}
	s.lastErr = ""
	s.prune()
	return info, nil
}

func (s *Service) write() (Info, error) {
	now := time.Now()
	name := prefix + now.Format("20060102-150405") + ".tar.gz"
	final := filepath.Join(s.opts.Dir, name)
	tmp, err := os.CreateTemp(s.opts.Dir, ".tmp-backup-*")
	if err != nil {
		return Info{}, err
	}
	ok := false
	defer func() {
		if !ok {
			tmp.Close()
			os.Remove(tmp.Name())
		}
	}()
	if err := tmp.Chmod(0o600); err != nil {
		return Info{}, err
	}

	gz := gzip.NewWriter(tmp)
	tw := tar.NewWriter(gz)
	included := []string{}

	// The database, consistent: copied inside one read transaction.
	if err := s.opts.DB.View(func(tx *bolt.Tx) error {
		if err := tw.WriteHeader(&tar.Header{Name: s.opts.DBName, Mode: 0o600, Size: tx.Size(), ModTime: now}); err != nil {
			return err
		}
		_, err := tx.WriteTo(tw)
		return err
	}); err != nil {
		return Info{}, fmt.Errorf("copying the database: %w", err)
	}
	included = append(included, s.opts.DBName)

	for _, f := range s.opts.Files {
		data, err := os.ReadFile(f.Path)
		if errors.Is(err, os.ErrNotExist) {
			continue
		}
		if err != nil {
			return Info{}, fmt.Errorf("reading %s: %w", f.Path, err)
		}
		if err := tw.WriteHeader(&tar.Header{Name: f.Name, Mode: 0o600, Size: int64(len(data)), ModTime: now}); err != nil {
			return Info{}, err
		}
		if _, err := tw.Write(data); err != nil {
			return Info{}, err
		}
		included = append(included, f.Name)
	}

	manifest, _ := json.MarshalIndent(map[string]any{
		"created": now.Format(time.RFC3339),
		"files":   included,
		"restore": "scripts/restore-backup.sh <this file>",
	}, "", "  ")
	if err := tw.WriteHeader(&tar.Header{Name: "manifest.json", Mode: 0o600, Size: int64(len(manifest)), ModTime: now}); err != nil {
		return Info{}, err
	}
	if _, err := tw.Write(manifest); err != nil {
		return Info{}, err
	}
	if err := tw.Close(); err != nil {
		return Info{}, err
	}
	if err := gz.Close(); err != nil {
		return Info{}, err
	}
	if err := tmp.Sync(); err != nil {
		return Info{}, err
	}
	if err := tmp.Close(); err != nil {
		return Info{}, err
	}
	if err := os.Rename(tmp.Name(), final); err != nil {
		return Info{}, err
	}
	ok = true
	st, err := os.Stat(final)
	if err != nil {
		return Info{}, err
	}
	return Info{Name: name, Size: st.Size(), Created: now}, nil
}

// list returns the backups in Dir, newest first.
func (s *Service) list() []Info {
	entries, err := os.ReadDir(s.opts.Dir)
	if err != nil {
		return nil
	}
	var out []Info
	for _, e := range entries {
		if e.IsDir() || !strings.HasPrefix(e.Name(), prefix) || !strings.HasSuffix(e.Name(), ".tar.gz") {
			continue
		}
		fi, err := e.Info()
		if err != nil {
			continue
		}
		out = append(out, Info{Name: e.Name(), Size: fi.Size(), Created: fi.ModTime()})
	}
	// Names carry the time, so they sort chronologically.
	sort.Slice(out, func(i, j int) bool { return out[i].Name > out[j].Name })
	return out
}

func (s *Service) prune() {
	all := s.list()
	for i := s.opts.Keep; i < len(all); i++ {
		if err := os.Remove(filepath.Join(s.opts.Dir, all[i].Name)); err != nil {
			log.Printf("backup: removing old %s: %v", all[i].Name, err)
		}
	}
}

// Status reports the backups for the admin page.
func (s *Service) Status() Status {
	s.mu.Lock()
	defer s.mu.Unlock()
	all := s.list()
	st := Status{Dir: s.opts.Dir, Backups: all, LastErr: s.lastErr, LastTry: s.lastTry,
		Interval: s.opts.Interval.String(), Keep: s.opts.Keep}
	if st.Backups == nil {
		st.Backups = []Info{}
	}
	if len(all) > 0 {
		st.Last = &all[0]
	}
	return st
}

// Open opens one backup by name for download — only a name found in Dir,
// never a path built from the request.
func (s *Service) Open(name string) (*os.File, os.FileInfo, error) {
	for _, b := range s.list() {
		if b.Name == name {
			f, err := os.Open(filepath.Join(s.opts.Dir, b.Name))
			if err != nil {
				return nil, nil, err
			}
			fi, err := f.Stat()
			if err != nil {
				f.Close()
				return nil, nil, err
			}
			return f, fi, nil
		}
	}
	return nil, nil, os.ErrNotExist
}

var _ io.Writer = (*tar.Writer)(nil)
