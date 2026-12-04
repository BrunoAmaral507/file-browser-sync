package fbhttp

import (
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// appInstaller is one desktop/Android installer this server offers
// (settings.Server.AppsDir), so the Dispositivos page can say "Baixar para
// Linux / Android" without a store or a GitHub release.
type appInstaller struct {
	Name     string    `json:"name"`
	Platform string    `json:"platform"`
	Kind     string    `json:"kind"`
	Size     int64     `json:"size"`
	Modified time.Time `json:"modified"`
}

// installerKinds maps a lowercase extension to its platform and kind; any
// other file in the directory is not offered.
var installerKinds = map[string][2]string{
	".deb":      {"linux", "deb"},
	".appimage": {"linux", "appimage"},
	".apk":      {"android", "apk"},
	".exe":      {"windows", "exe"},
	".msi":      {"windows", "msi"},
}

// listInstallers reads only regular files directly in dir with an installer
// extension, newest first. An unset or missing dir offers nothing.
func listInstallers(dir string) []appInstaller {
	if dir == "" {
		return []appInstaller{}
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		return []appInstaller{}
	}
	list := []appInstaller{}
	for _, e := range entries {
		if !e.Type().IsRegular() {
			continue
		}
		kind, ok := installerKinds[strings.ToLower(filepath.Ext(e.Name()))]
		if !ok {
			continue
		}
		info, err := e.Info()
		if err != nil {
			continue
		}
		list = append(list, appInstaller{
			Name: e.Name(), Platform: kind[0], Kind: kind[1],
			Size: info.Size(), Modified: info.ModTime(),
		})
	}
	sort.Slice(list, func(i, j int) bool { return list[i].Modified.After(list[j].Modified) })
	return list
}

// appsHandler: GET /api/apps/ lists the installers; GET /api/apps/{name}
// downloads one. Any logged-in user (the cookie is enough for a GET, so a
// plain link works). The name is matched against the listing, never used
// to build a path, so nothing outside the directory can be reached.
var appsHandler = withUser(func(w http.ResponseWriter, r *http.Request, d *data) (int, error) {
	list := listInstallers(d.server.AppsDir)
	name := strings.TrimPrefix(r.URL.Path, "/")
	if name == "" {
		return renderJSON(w, r, list)
	}
	for _, app := range list {
		if app.Name != name {
			continue
		}
		f, err := os.Open(filepath.Join(d.server.AppsDir, app.Name))
		if err != nil {
			return http.StatusNotFound, nil
		}
		defer f.Close()
		contentType := "application/octet-stream"
		if app.Kind == "apk" {
			contentType = "application/vnd.android.package-archive"
		}
		w.Header().Set("Content-Type", contentType)
		w.Header().Set("Content-Disposition", `attachment; filename="`+app.Name+`"`)
		http.ServeContent(w, r, app.Name, app.Modified, f)
		return 0, nil
	}
	return http.StatusNotFound, nil
})
