package sync

import (
	"testing"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
)

func TestParseVersionName(t *testing.T) {
	cases := []struct {
		name, original string
		ok             bool
	}{
		{"relatorio~20261017-134407.txt", "relatorio.txt", true},
		{"arquivo.tar~20261017-134407.gz", "arquivo.tar.gz", true},
		{"sem-extensao~20261017-134407", "sem-extensao", true},
		{"com~til~20261017-134407.txt", "com~til.txt", true},
		{"nao-e-versao.txt", "", false},
		{"data-invalida~20261399-999999.txt", "", false},
	}
	for _, c := range cases {
		original, taken, ok := parseVersionName(c.name)
		if ok != c.ok || original != c.original {
			t.Errorf("parseVersionName(%q) = %q, %v; want %q, %v", c.name, original, ok, c.original, c.ok)
		}
		if ok && taken.Format(versionTimeFormat) != "20261017-134407" {
			t.Errorf("parseVersionName(%q) time = %v", c.name, taken)
		}
	}
}

// versions builds n versions of one file in folder f, one hour apart, the
// newest at now-1h; each is size bytes.
func versions(f *SyncFolder, file string, n int, size int64, now time.Time) []versionFile {
	var out []versionFile
	for i := n; i >= 1; i-- {
		out = append(out, versionFile{
			folder:    f,
			abs:       file + "@" + now.Add(-time.Duration(i)*time.Hour).Format(versionTimeFormat),
			versionOf: file,
			taken:     now.Add(-time.Duration(i) * time.Hour),
			size:      size,
		})
	}
	return out
}

func names(vs []versionFile) map[string]bool {
	m := map[string]bool{}
	for _, v := range vs {
		m[v.abs] = true
	}
	return m
}

func TestPlanPrune(t *testing.T) {
	now := time.Date(2026, 10, 17, 12, 0, 0, 0, time.Local)
	f := &SyncFolder{ID: "f1"}
	g := &SyncFolder{ID: "f2"}

	t.Run("per file keeps the newest of each file", func(t *testing.T) {
		all := append(versions(f, "a.txt", 4, 10, now), versions(g, "a.txt", 2, 10, now)...)
		out := planPrune(all, retention.Policy{KeepPerFile: 2}, now)
		if len(out) != 2 {
			t.Fatalf("removed %d, want the 2 oldest of f1/a.txt (same name in another folder is another file)", len(out))
		}
		for _, v := range out {
			if v.folder != f || v.taken.After(now.Add(-3*time.Hour)) {
				t.Errorf("removed a version that should stay: %+v", v)
			}
		}
	})

	t.Run("age", func(t *testing.T) {
		all := versions(f, "a.txt", 5, 10, now)
		old := versionFile{folder: f, abs: "old", versionOf: "b.txt", taken: now.AddDate(0, 0, -40), size: 1}
		out := planPrune(append(all, old), retention.Policy{KeepPerFile: 9, MaxAgeDays: 30}, now)
		if len(out) != 1 || out[0].abs != "old" {
			t.Fatalf("removed %v, want only the 40-day-old version", names(out))
		}
	})

	t.Run("total files drops the oldest across files", func(t *testing.T) {
		all := append(versions(f, "a.txt", 3, 10, now), versions(f, "b.txt", 3, 10, now.Add(-30*time.Minute))...)
		out := planPrune(all, retention.Policy{KeepPerFile: 9, MaxTotalFiles: 4}, now)
		if len(out) != 2 {
			t.Fatalf("removed %d, want 2 to leave 4", len(out))
		}
		for _, v := range out {
			if v.versionOf != "b.txt" && v.taken.After(now.Add(-3*time.Hour)) {
				t.Errorf("not the oldest: %+v", v)
			}
		}
	})

	t.Run("total bytes", func(t *testing.T) {
		all := versions(f, "a.txt", 4, 100, now)
		out := planPrune(all, retention.Policy{KeepPerFile: 9, MaxTotalBytes: 250}, now)
		if len(out) != 2 {
			t.Fatalf("removed %d, want 2 (400 B → 200 B under a 250 B cap)", len(out))
		}
	})

	t.Run("limits combine and never remove twice", func(t *testing.T) {
		all := versions(f, "a.txt", 6, 100, now)
		out := planPrune(all, retention.Policy{KeepPerFile: 4, MaxTotalFiles: 3, MaxTotalBytes: 150}, now)
		if len(out) != 5 || len(names(out)) != 5 {
			t.Fatalf("removed %d (%d distinct), want 5 distinct: keep 4 → total 3 → 150 B leaves 1", len(out), len(names(out)))
		}
	})

	t.Run("nothing configured removes nothing beyond the default per file", func(t *testing.T) {
		all := versions(f, "a.txt", 5, 10, now)
		if out := planPrune(all, retention.Default(), now); len(out) != 0 {
			t.Fatalf("removed %d with the default policy and 5 versions", len(out))
		}
	})
}

func TestHeldDeletionsOnlyDeletionsInsideTheFolder(t *testing.T) {
	files, dirs := heldDeletions([]stNeedFile{
		{Name: "novo.txt", Deleted: false},
		{Name: "a/b.txt", Deleted: true},
		{Name: "velho.txt", Deleted: true},
		{Name: "../../etc/passwd", Deleted: true},
		{Name: ".stversions/x~20260101-000000.txt", Deleted: true},
		{Name: "a", Type: "FILE_INFO_TYPE_DIRECTORY", Deleted: true},
		{Name: "a/sub", Type: "FILE_INFO_TYPE_DIRECTORY", Deleted: true},
	})
	if len(files) != 3 || files[0] != "a/b.txt" || files[1] != "etc/passwd" || files[2] != "velho.txt" {
		// "../../etc/passwd" is cleaned to stay inside the folder root.
		t.Fatalf("files = %v", files)
	}
	if len(dirs) != 2 || dirs[0] != "a/sub" || dirs[1] != "a" {
		t.Fatalf("dirs = %v, want deepest first", dirs)
	}
}
