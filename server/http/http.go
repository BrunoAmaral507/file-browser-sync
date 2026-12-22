package fbhttp

import (
	"io/fs"
	"net/http"

	"github.com/gorilla/mux"
	"github.com/spf13/afero"

	"github.com/brunoamaral507/file-browser-sync/server/files"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
)

type modifyRequest struct {
	What            string   `json:"what"`             // Answer to: what data type?
	Which           []string `json:"which"`            // Answer to: which fields?
	CurrentPassword string   `json:"current_password"` // Answer to: user logged password
}

func NewHandler(
	imgSvc ImgService,
	fileCache FileCache,
	uploadCache UploadCache,
	store *storage.Storage,
	server *settings.Server,
	assetsFs fs.FS,
	syncService *fbsync.Service,
) (http.Handler, error) {
	server.Clean()
	server.CaseInsensitiveFs = files.CaseInsensitive(afero.NewOsFs(), server.Root)

	r := mux.NewRouter()
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Security-Policy", `default-src 'self'; style-src 'unsafe-inline'; frame-ancestors 'self';`)
			next.ServeHTTP(w, r)
		})
	})
	index, static := getStaticHandlers(store, server, assetsFs)

	monkey := func(fn handleFunc, prefix string) http.Handler {
		return handle(fn, prefix, store, server)
	}

	r.HandleFunc("/health", healthHandler)
	r.PathPrefix("/static").Handler(static)
	r.NotFoundHandler = index

	api := r.PathPrefix("/api").Subrouter()

	tokenExpirationTime := server.GetTokenExpirationTime(DefaultTokenExpirationTime)
	api.Handle("/login", monkey(loginRateLimited(loginHandler(tokenExpirationTime)), ""))
	api.Handle("/signup", monkey(guessRateLimited("signup", nil, signupAttempt, signupHandler), ""))
	api.Handle("/renew", monkey(renewHandler(tokenExpirationTime), ""))
	api.Handle("/logout", monkey(logoutHandler, "")).Methods("POST")
	api.PathPrefix("/apps").Handler(monkey(appsHandler, "/api/apps")).Methods("GET")

	users := api.PathPrefix("/users").Subrouter()
	users.Handle("", monkey(usersGetHandler, "")).Methods("GET")
	users.Handle("", monkey(userPostHandler, "")).Methods("POST")
	users.Handle("/{id:[0-9]+}", monkey(afterRetentionChange(userPutHandler, syncService, false), "")).Methods("PUT")
	users.Handle("/{id:[0-9]+}", monkey(userGetHandler, "")).Methods("GET")
	users.Handle("/{id:[0-9]+}", monkey(userDeleteHandler, "")).Methods("DELETE")
	users.Handle("/{id:[0-9]+}/usage", monkey(userUsageHandler, "")).Methods("GET")

	api.PathPrefix("/resources/recursive").Handler(mountable(monkey(resourceGetRecursiveHandler, "/api/resources/recursive"), "")).Methods("GET")
	api.PathPrefix("/resources").Handler(mountable(monkey(resourceGetHandler, "/api/resources"), "")).Methods("GET")
	api.PathPrefix("/resources").Handler(mountable(monkey(noticingSyncWrites(syncService, resourceDeleteHandler(fileCache, syncService)), "/api/resources"), "")).Methods("DELETE")
	api.PathPrefix("/resources").Handler(mountable(monkey(noticingSyncWrites(syncService, resourcePostHandler(fileCache, syncService)), "/api/resources"), "")).Methods("POST")
	api.PathPrefix("/resources").Handler(mountable(monkey(noticingSyncWrites(syncService, resourcePutHandler(syncService)), "/api/resources"), "")).Methods("PUT")
	api.PathPrefix("/resources").Handler(mountable(monkey(noticingSyncWrites(syncService, resourcePatchHandler(fileCache, syncService)), "/api/resources"), "")).Methods("PATCH")

	api.PathPrefix("/tus").Handler(mountable(monkey(noticingSyncWrites(syncService, tusPostHandler(uploadCache, syncService)), "/api/tus"), "")).Methods("POST")
	api.PathPrefix("/tus").Handler(mountable(monkey(tusHeadHandler(uploadCache), "/api/tus"), "")).Methods("HEAD", "GET")
	api.PathPrefix("/tus").Handler(mountable(monkey(noticingSyncWrites(syncService, tusPatchHandler(uploadCache, syncService)), "/api/tus"), "")).Methods("PATCH")
	api.PathPrefix("/tus").Handler(mountable(monkey(tusDeleteHandler(uploadCache), "/api/tus"), "")).Methods("DELETE")

	api.PathPrefix("/usage").Handler(monkey(diskUsage, "/api/usage")).Methods("GET")
	api.PathPrefix("/size").Handler(mountable(monkey(sizeHandler, "/api/size"), "")).Methods("GET")

	api.Handle("/groups", monkey(groupsListHandler, "")).Methods("GET")
	api.Handle("/groups", monkey(groupCreateHandler, "")).Methods("POST")
	api.Handle("/groups/{id:[0-9]+}", monkey(groupGetHandler, "")).Methods("GET")
	api.Handle("/groups/{id:[0-9]+}", monkey(groupUpdateHandler, "")).Methods("PUT")
	api.Handle("/groups/{id:[0-9]+}", monkey(groupDeleteHandler, "")).Methods("DELETE")
	api.Handle("/groups/{id:[0-9]+}/leave", monkey(groupLeaveHandler, "")).Methods("POST")
	api.Handle("/groups/{id:[0-9]+}/grants", monkey(groupGrantsHandler, "")).Methods("GET")
	api.Handle("/directory", monkey(directoryHandler, "")).Methods("GET")

	// "Compartilhar com…": the owner's side, then what others shared with
	// me — the same file handlers, reached through a grant (http/grants.go).
	// Registered before the public links: their PathPrefix("/share") would
	// also catch "/shared".
	api.Handle("/grants", monkey(grantsListHandler, "")).Methods("GET")
	api.Handle("/grants", monkey(grantCreateHandler, "")).Methods("POST")
	api.Handle("/grants/{id:[0-9]+}", monkey(grantUpdateHandler, "")).Methods("PUT")
	api.Handle("/grants/{id:[0-9]+}", monkey(grantDeleteHandler, "")).Methods("DELETE")
	api.Handle("/shared", monkey(sharedListHandler, "")).Methods("GET")
	api.Handle("/shared/{grant:[0-9]+}", monkey(sharedInfoHandler, "")).Methods("GET")
	api.Handle("/shared/{grant:[0-9]+}", monkey(sharedLeaveHandler, "")).Methods("DELETE")
	api.Handle("/shared/{grant:[0-9]+}/sync", monkey(sharedSyncHandler, "")).Methods("POST")
	shared := func(kind string, fn handleFunc) http.Handler { return sharedRoute(kind, fn, store, server) }
	sh := api.PathPrefix("/shared/{grant:[0-9]+}").Subrouter()
	sh.PathPrefix("/resources").Handler(shared("resources", resourceGetHandler)).Methods("GET")
	sh.PathPrefix("/resources").Handler(shared("resources", noticingSyncWrites(syncService, resourceDeleteHandler(fileCache, syncService)))).Methods("DELETE")
	sh.PathPrefix("/resources").Handler(shared("resources", noticingSyncWrites(syncService, resourcePostHandler(fileCache, syncService)))).Methods("POST")
	sh.PathPrefix("/resources").Handler(shared("resources", noticingSyncWrites(syncService, resourcePutHandler(syncService)))).Methods("PUT")
	sh.PathPrefix("/resources").Handler(shared("resources", noticingSyncWrites(syncService, resourcePatchHandler(fileCache, syncService)))).Methods("PATCH")
	sh.PathPrefix("/tus").Handler(shared("tus", noticingSyncWrites(syncService, tusPostHandler(uploadCache, syncService)))).Methods("POST")
	sh.PathPrefix("/tus").Handler(shared("tus", tusHeadHandler(uploadCache))).Methods("HEAD", "GET")
	sh.PathPrefix("/tus").Handler(shared("tus", noticingSyncWrites(syncService, tusPatchHandler(uploadCache, syncService)))).Methods("PATCH")
	sh.PathPrefix("/tus").Handler(shared("tus", tusDeleteHandler(uploadCache))).Methods("DELETE")
	sh.PathPrefix("/raw").Handler(shared("raw", refusingFormerPaths(syncService, rawHandler))).Methods("GET")
	sh.PathPrefix("/preview/{size}/{path:.*}").
		Handler(shared("preview", previewHandler(imgSvc, fileCache, server.EnableThumbnails, server.ResizePreview))).Methods("GET")
	sh.PathPrefix("/search").Handler(shared("search", searchHandler)).Methods("GET")
	sh.PathPrefix("/size").Handler(shared("size", sizeHandler)).Methods("GET")
	sh.PathPrefix("/subtitle").Handler(shared("subtitle", subtitleHandler)).Methods("GET")

	api.Handle("/shares", monkey(shareListHandler, "")).Methods("GET")
	api.PathPrefix("/share").Handler(monkey(shareGetsHandler, "/api/share")).Methods("GET")
	api.PathPrefix("/share").Handler(monkey(sharePostHandler, "/api/share")).Methods("POST")
	api.PathPrefix("/share").Handler(monkey(shareDeleteHandler, "/api/share")).Methods("DELETE")

	api.Handle("/settings", monkey(settingsGetHandler, "")).Methods("GET")
	api.Handle("/settings", monkey(afterRetentionChange(settingsPutHandler, syncService, true), "")).Methods("PUT")
	api.Handle("/backup", monkey(backupStatusHandler, "")).Methods("GET")
	api.Handle("/backup", monkey(backupNowHandler, "")).Methods("POST")
	api.Handle("/backup/download/{name}", monkey(backupDownloadHandler, "")).Methods("GET")

	api.PathPrefix("/raw").Handler(mountable(monkey(refusingFormerPaths(syncService, rawHandler), "/api/raw"), "")).Methods("GET")
	api.PathPrefix("/preview/{size}/{path:.*}").
		Handler(mountable(monkey(previewHandler(imgSvc, fileCache, server.EnableThumbnails, server.ResizePreview), "/api/preview"), "path")).Methods("GET")
	api.PathPrefix("/command").Handler(monkey(commandsHandler, "/api/command")).Methods("GET")
	api.PathPrefix("/search").Handler(mountable(monkey(searchHandler, "/api/search"), "")).Methods("GET")
	api.PathPrefix("/subtitle").Handler(mountable(monkey(subtitleHandler, "/api/subtitle"), "")).Methods("GET")

	syncRouter := api.PathPrefix("/sync").Subrouter()
	syncRouter.Handle("/folders", monkey(syncFoldersHandler(syncService), "")).Methods("GET", "POST")
	syncRouter.Handle("/folders/{id}", monkey(syncFolderHandler(syncService), "")).Methods("GET", "DELETE")
	syncRouter.Handle("/folders/{id}/pause", monkey(syncFolderPauseHandler(syncService, true), "")).Methods("POST")
	syncRouter.Handle("/folders/{id}/resume", monkey(syncFolderPauseHandler(syncService, false), "")).Methods("POST")
	syncRouter.Handle("/folders/{id}/settings", monkey(syncFolderSettingsHandler(syncService), "")).Methods("PUT")
	syncRouter.Handle("/folders/{id}/status", monkey(syncFolderStatusHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/folders/{id}/errors", monkey(syncFolderErrorsHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/folders/{id}/ignores", monkey(syncFolderIgnoresHandler(syncService), "")).Methods("GET", "PUT")
	syncRouter.Handle("/folders/{id}/tree", monkey(syncFolderTreeHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/folders/{id}/ignored", monkey(syncFolderIgnoredHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/folders/{id}/conflicts", monkey(syncFolderConflictsHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/folders/{id}/conflicts/resolve", monkey(syncFolderConflictResolveHandler(syncService), "")).Methods("POST")
	syncRouter.Handle("/folders/{id}/versions", monkey(syncFolderVersionsHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/folders/{id}/versions", monkey(syncFolderVersionsPurgeHandler(syncService), "")).Methods("DELETE")
	syncRouter.Handle("/retention", monkey(syncRetentionHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/trash", monkey(syncTrashHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/trash/empty", monkey(syncTrashEmptyHandler(syncService), "")).Methods("POST")
	syncRouter.Handle("/folders/{id}/versions/restore", monkey(syncFolderVersionRestoreHandler(syncService), "")).Methods("POST")
	syncRouter.Handle("/folders/{id}/versions/file", monkey(syncFolderVersionFileHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/events", monkey(syncEventsHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/tunnel", monkey(syncTunnelHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/engine/status", monkey(syncEngineStatusHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/server-device", monkey(syncServerDeviceHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/engine/restart", monkey(syncEngineRestartHandler(syncService), "")).Methods("POST")
	syncRouter.Handle("/engine/logs", monkey(syncEngineLogsHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/engine/disk-alerts", monkey(syncDiskAlertsHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/engine/orphan-devices", monkey(syncOrphanDevicesHandler(syncService), "")).Methods("GET", "DELETE")
	syncRouter.Handle("/devices/pairing-code", monkey(syncPairingCodeHandler(syncService), "")).Methods("POST")
	syncRouter.Handle("/devices/pair", monkey(guessRateLimited("pair", nil, pairGuessFailed, syncPairDeviceHandler(syncService)), "")).Methods("POST")
	syncRouter.Handle("/devices", monkey(syncDevicesHandler(syncService), "")).Methods("GET")
	syncRouter.Handle("/devices/{id}", monkey(syncDeviceDeleteHandler(syncService), "")).Methods("DELETE")
	syncRouter.Handle("/audit", monkey(syncAuditHandler(syncService), "")).Methods("GET")

	public := api.PathPrefix("/public").Subrouter()
	public.PathPrefix("/dl").Handler(monkey(guessRateLimited("share", shareHashKey, shareGuessFailed, publicDlHandler), "/api/public/dl/")).Methods("GET")
	public.PathPrefix("/share").Handler(monkey(guessRateLimited("share", shareHashKey, shareGuessFailed, publicShareHandler), "/api/public/share/")).Methods("GET")

	return stripPrefix(server.BaseURL, r), nil
}
