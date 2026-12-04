package backup

import (
	"archive/tar"
	"compress/gzip"
	"io"
	"os"
	"path/filepath"
	"testing"
	"time"

	bolt "go.etcd.io/bbolt"
)

func readArchive(t *testing.T, path string) map[string][]byte {
	t.Helper()
	f, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	gz, err := gzip.NewReader(f)
	if err != nil {
		t.Fatal(err)
	}
	tr := tar.NewReader(gz)
	out := map[string][]byte{}
	for {
		h, err := tr.Next()
		if err == io.EOF {
			return out
		}
		if err != nil {
			t.Fatal(err)
		}
		b, _ := io.ReadAll(tr)
		out[h.Name] = b
	}
}

// A backup holds a consistent copy of the database (openable, with the
// data written before it), the extra files that exist, and a manifest;
// only the newest Keep stay.
func TestBackupContentsAndRotation(t *testing.T) {
	dir := t.TempDir()
	db, err := bolt.Open(filepath.Join(dir, "live.db"), 0o600, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := db.Update(func(tx *bolt.Tx) error {
		b, err := tx.CreateBucketIfNotExists([]byte("users"))
		if err != nil {
			return err
		}
		return b.Put([]byte("bruno"), []byte("dados"))
	}); err != nil {
		t.Fatal(err)
	}
	cert := filepath.Join(dir, "cert.pem")
	if err := os.WriteFile(cert, []byte("CERT"), 0o600); err != nil {
		t.Fatal(err)
	}
	out := filepath.Join(dir, "backups")
	s, err := New(Options{Dir: out, DB: db, Keep: 2, Interval: time.Hour, Files: []File{
		{Path: cert, Name: "syncthing/cert.pem"},
		{Path: filepath.Join(dir, "missing.xml"), Name: "syncthing/config.xml"},
	}})
	if err != nil {
		t.Fatal(err)
	}

	info, err := s.Now()
	if err != nil {
		t.Fatalf("Now: %v", err)
	}
	files := readArchive(t, filepath.Join(out, info.Name))
	if string(files["syncthing/cert.pem"]) != "CERT" {
		t.Errorf("cert.pem missing or wrong: %q", files["syncthing/cert.pem"])
	}
	if _, ok := files["syncthing/config.xml"]; ok {
		t.Error("a missing file should be skipped, not included empty")
	}
	if _, ok := files["manifest.json"]; !ok {
		t.Error("no manifest")
	}
	restored := filepath.Join(dir, "restored.db")
	if err := os.WriteFile(restored, files["filebrowser.db"], 0o600); err != nil {
		t.Fatal(err)
	}
	rdb, err := bolt.Open(restored, 0o600, &bolt.Options{ReadOnly: true})
	if err != nil {
		t.Fatalf("the copied database does not open: %v", err)
	}
	var got []byte
	_ = rdb.View(func(tx *bolt.Tx) error {
		got = append(got, tx.Bucket([]byte("users")).Get([]byte("bruno"))...)
		return nil
	})
	rdb.Close()
	if string(got) != "dados" {
		t.Errorf("restored value = %q", got)
	}

	for i := 0; i < 3; i++ {
		time.Sleep(1100 * time.Millisecond) // names have second resolution
		if _, err := s.Now(); err != nil {
			t.Fatal(err)
		}
	}
	st := s.Status()
	if len(st.Backups) != 2 || st.Last == nil || st.Last.Name != st.Backups[0].Name {
		t.Fatalf("after 4 backups with Keep 2: %+v", st)
	}
	if _, _, err := s.Open("../live.db"); err == nil {
		t.Error("Open must only serve names found among the backups")
	}
	leftovers, _ := filepath.Glob(filepath.Join(out, ".tmp-backup-*"))
	if len(leftovers) > 0 {
		t.Errorf("temp files left: %v", leftovers)
	}
}
