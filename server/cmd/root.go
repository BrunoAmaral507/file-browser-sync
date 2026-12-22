package cmd

import (
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/spf13/afero"
	"github.com/spf13/cobra"
	"github.com/spf13/pflag"
	"github.com/spf13/viper"
	lumberjack "gopkg.in/natefinch/lumberjack.v2"

	"github.com/brunoamaral507/file-browser-sync/server/auth"
	"github.com/brunoamaral507/file-browser-sync/server/backup"
	"github.com/brunoamaral507/file-browser-sync/server/diskcache"
	"github.com/brunoamaral507/file-browser-sync/server/frontend"
	fbhttp "github.com/brunoamaral507/file-browser-sync/server/http"
	"github.com/brunoamaral507/file-browser-sync/server/img"
	"github.com/brunoamaral507/file-browser-sync/server/quota"
	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/settings"
	"github.com/brunoamaral507/file-browser-sync/server/sharing"
	"github.com/brunoamaral507/file-browser-sync/server/storage"
	fbsync "github.com/brunoamaral507/file-browser-sync/server/sync"
	"github.com/brunoamaral507/file-browser-sync/server/syncthingmgr"
	"github.com/brunoamaral507/file-browser-sync/server/users"
)

func init() {
	rootCmd.SilenceUsage = true

	cobra.MousetrapHelpText = ""

	rootCmd.SetVersionTemplate("File Browser version {{printf \"%s\" .Version}}\n")

	// Flags available across the whole program
	persistent := rootCmd.PersistentFlags()
	persistent.StringP("config", "c", "", "config file path")
	persistent.StringP("database", "d", "./filebrowser.db", "database path")

	// Runtime flags for the root command
	flags := rootCmd.Flags()
	flags.Bool("noauth", false, "use the noauth auther when using quick setup")
	flags.String("username", "admin", "username for the first user when using quick setup")
	flags.String("password", "", "password (plain or bcrypt hash) for the first user when using quick setup")
	flags.Uint32("socketPerm", 0666, "unix socket file permissions")
	flags.String("cacheDir", "", "file cache directory (disabled if empty)")
	flags.Int("imageProcessors", 4, "image processors count")
	addServerFlags(flags)
}

// addServerFlags adds server related flags to the given FlagSet. These flags are available
// in both the root command, config set and config init commands.
func addServerFlags(flags *pflag.FlagSet) {
	flags.StringP("address", "a", "127.0.0.1", "address to listen on")
	flags.StringP("log", "l", "stdout", "log output")
	flags.StringP("port", "p", "8080", "port to listen on")
	flags.StringP("cert", "t", "", "tls certificate")
	flags.StringP("key", "k", "", "tls key")
	flags.StringP("root", "r", ".", "root to prepend to relative paths")
	flags.String("socket", "", "socket to listen to (cannot be used with address, port, cert nor key flags)")
	flags.StringP("baseURL", "b", "", "base url")
	flags.String("tokenExpirationTime", "2h", "user session timeout")
	flags.Bool("disableThumbnails", false, "disable image thumbnails")
	flags.Bool("disablePreviewResize", false, "disable resize of image previews")
	flags.Bool("disableExec", true, "disables Command Runner feature")
	flags.Bool("disableTypeDetectionByHeader", false, "disables type detection by reading file headers")
	flags.Bool("disableImageResolutionCalc", false, "disables image resolution calculation by reading image files")
	flags.Bool("followExternalSymlinks", false, "follow symlinks whose target is outside the user scope (unsafe)")
	flags.String("trustedProxies", "", "comma-separated IPs/CIDRs of reverse proxies whose X-Forwarded-For is trusted (empty: ignore those headers)")
	flags.String("appsDir", "", "directory with the desktop/Android installers offered to logged-in users (empty: none)")
	flags.String("backupDir", "", "directory for automatic backups of the database and the sync identity — preferably on another disk (empty: no backups)")
	flags.Int("backupKeep", 14, "how many automatic backups to keep")
	flags.Duration("backupInterval", 24*time.Hour, "how often an automatic backup is taken")
	flags.String("syncthingBinary", "", "path to a Syncthing binary to manage as a sidecar (leave empty to disable file sync)")
	flags.String("syncthingHome", "", "directory for the Syncthing sidecar's config/data (defaults to a 'syncthing' folder next to the database)")
	flags.Int("syncPort", 0, "port (TCP and UDP) the sidecar accepts sync connections on; clients learn it on their own (0: leave Syncthing's own)")
	flags.String("syncAddress", "", "host (or host:port, or tcp://host:port) devices should dial for sync when it is not the host the API answers on — behind a CDN or an HTTP-only tunnel (empty: the API's own host)")
	flags.Bool("syncPublicServers", false, "let the sidecar use Syncthing's global discovery servers and public relays (off: this server talks to no third-party infrastructure, and its sync port must be reachable)")
}

var rootCmd = &cobra.Command{
	Use:   "filebrowser",
	Short: "A stylish web-based file browser",
	Long: `File Browser CLI lets you create the database to use with File Browser,
manage your users and all the configurations without accessing the
web interface.

If you've never run File Browser, you'll need to have a database for
it. Don't worry: you don't need to setup a separate database server.
We're using Bolt DB which is a single file database and all managed
by ourselves.

For this command, all flags are available as environmental variables,
except for "--config", which specifies the configuration file to use.
The environment variables are prefixed by "FB_" followed by the flag name in
UPPER_SNAKE_CASE. For example, the flag "--disablePreviewResize" is available
as FB_DISABLE_PREVIEW_RESIZE.

If "--config" is not specified, File Browser will look for a configuration
file named .filebrowser.{json, toml, yaml, yml} in the following directories:

- ./
- $HOME/
- /etc/filebrowser/

**Note:** Only the options listed below can be set via the config file or
environment variables. Other configuration options live exclusively in the
database and so they must be set by the "config set" or "config
import" commands.

The precedence of the configuration values are as follows:

- Flags
- Environment variables
- Configuration file
- Database values
- Defaults

Also, if the database path doesn't exist, File Browser will enter into
the quick setup mode and a new database will be bootstrapped and a new
user created with the credentials from options "username" and "password".`,
	RunE: withViperAndStore(func(_ *cobra.Command, _ []string, v *viper.Viper, st *store) error {
		if !st.databaseExisted {
			err := quickSetup(v, st.Storage)
			if err != nil {
				return err
			}
		}

		// build img service
		imgWorkersCount := v.GetInt("imageProcessors")
		if imgWorkersCount < 1 {
			return errors.New("image resize workers count could not be < 1")
		}
		imageService := img.New(imgWorkersCount)

		var fileCache diskcache.Interface = diskcache.NewNoOp()
		cacheDir := v.GetString("cacheDir")
		if cacheDir != "" {
			if err := os.MkdirAll(cacheDir, 0700); err != nil {
				return fmt.Errorf("can't make directory %s: %w", cacheDir, err)
			}
			fileCache = diskcache.New(afero.NewOsFs(), cacheDir)
		}

		uploadCache := fbhttp.NewUploadCache()

		server, err := getServerSettings(v, st.Storage)
		if err != nil {
			return err
		}
		setupLog(server.Log)

		log.Println("NOTICE: File Browser is being wound down.")
		log.Println("NOTICE: The project is archived on 2026-09-01, after which there will be no")
		log.Println("NOTICE: further releases and no security fixes. Known unfixed issues are at")
		log.Println("NOTICE: https://github.com/filebrowser/filebrowser/security/advisories")

		root, err := filepath.Abs(server.Root)
		if err != nil {
			return err
		}
		server.Root = root

		adr := server.Address + ":" + server.Port

		var listener net.Listener

		switch {
		case server.Socket != "":
			listener, err = net.Listen("unix", server.Socket)
			if err != nil {
				return err
			}
			socketPerm := v.GetUint32("socketPerm")
			err = os.Chmod(server.Socket, os.FileMode(socketPerm))
			if err != nil {
				return err
			}
		case server.TLSKey != "" && server.TLSCert != "":
			cer, err := tls.LoadX509KeyPair(server.TLSCert, server.TLSKey)
			if err != nil {
				return err
			}
			listener, err = tls.Listen("tcp", adr, &tls.Config{
				MinVersion:   tls.VersionTLS12,
				Certificates: []tls.Certificate{cer}},
			)
			if err != nil {
				return err
			}
		default:
			listener, err = net.Listen("tcp", adr)
			if err != nil {
				return err
			}
		}

		assetsFs, err := fs.Sub(frontend.Assets(), "dist")
		if err != nil {
			panic(err)
		}

		var syncService *fbsync.Service
		if syncthingBinary := v.GetString("syncthingBinary"); syncthingBinary != "" {
			syncthingHome := v.GetString("syncthingHome")
			if syncthingHome == "" {
				dbPath, err := filepath.Abs(v.GetString("database"))
				if err != nil {
					return err
				}
				syncthingHome = filepath.Join(filepath.Dir(dbPath), "syncthing")
			}

			engine, err := syncthingmgr.New(syncthingmgr.Options{BinaryPath: syncthingBinary, HomeDir: syncthingHome})
			if err != nil {
				return fmt.Errorf("configuring syncthing sidecar: %w", err)
			}

			startCtx, cancelStart := context.WithTimeout(context.Background(), 30*time.Second)
			startErr := engine.Start(startCtx)
			cancelStart()
			if startErr != nil {
				// The service exists all the same: the engine keeps retrying
				// on its own, and a sidecar that comes up late syncs like any
				// other. Without the service, a delete on the web would skip
				// the Lixeira and nothing would watch the disks.
				log.Printf("WARNING: Syncthing sidecar is not up yet, file sync unavailable until it is: %v", startErr)
			}
			defer func() { _ = engine.Stop() }()
			syncService = fbsync.NewService(st.Storage.Sync, st.Storage.Users, server.Root, server.FollowExternalSymlinks, engine)

			// Retention of old versions (and the Lixeira among them):
			// the admin's instance default, read fresh each time so a
			// saved change applies at once; whether versions count in
			// the quota; and the hourly pruner — see versionprune.go.
			syncService.SetRetentionDefault(func() *retention.Policy {
				current, err := st.Storage.Settings.Get()
				if err != nil {
					return nil
				}
				return current.VersionRetention
			})
			quota.ExcludeVersionsFor = func(userID uint) bool {
				return !syncService.EffectivePolicy(userID).CountsTowardQuota
			}
			syncService.SetShareMover(st.Storage.Grants.MoveSynced)
			go syncService.RunVersionPruner(context.Background(), fbsync.VersionPruneInterval)
			// A held folder (quota full) still gets its devices'
			// deletions applied — see sync/quotamonitor.go.
			go syncService.RunQuotaHold(context.Background(), fbsync.QuotaHoldInterval)
			// Folder sizes in the listing forget what Syncthing changed.
			go syncService.WatchContentChanges(context.Background(), fbhttp.ForgetDirSize)

			// Catches up folders created before VersionsToKeep/
			// MaxConflicts/IgnoreDelete existed — see
			// Service.EnsureFolderSyncSettings. Backgrounded and only
			// logged on failure: it must not delay the server answering
			// requests.
			go retrySync("default sync settings of existing folders", syncService.EnsureFolderSyncSettings)

			// The sidecar's own network: which port it listens on, and
			// whether it is allowed to use Syncthing's public discovery
			// and relay servers at all — see
			// Service.EnsureEngineOptions. Same treatment as the pass
			// above: backgrounded, and a failure only logged, since the
			// previous configuration keeps syncing either way.
			engineOpts := fbsync.EngineOptions{
				ListenPort:       v.GetInt("syncPort"),
				UsePublicServers: v.GetBool("syncPublicServers"),
			}
			go retrySync("sync engine options", func(ctx context.Context) error {
				return syncService.EnsureEngineOptions(ctx, engineOpts)
			})

			// Pauses a folder whose .stfolder marker vanished (external
			// disk unmounted) and resumes it once the marker is back —
			// see Service.RunDiskMonitor. Runs for the process lifetime.
			go syncService.RunDiskMonitor(context.Background(), fbsync.DiskMonitorInterval)

			// Folders shared with people reach their devices: on every
			// change (Kick) and each minute as a safety net.
			sharingMgr := sharing.New(st.Storage, syncService)
			fbhttp.SetSharing(sharingMgr)
			go sharingMgr.Run(context.Background(), time.Minute)
		}

		// What the server can't rebuild: the database, the Syncthing
		// identity and config, the settings file — see package backup.
		if dir := v.GetString("backupDir"); dir != "" {
			stHome := v.GetString("syncthingHome")
			if stHome == "" {
				if dbPath, err := filepath.Abs(v.GetString("database")); err == nil {
					stHome = filepath.Join(filepath.Dir(dbPath), "syncthing")
				}
			}
			files := []backup.File{
				{Path: filepath.Join(stHome, "cert.pem"), Name: "syncthing/cert.pem"},
				{Path: filepath.Join(stHome, "key.pem"), Name: "syncthing/key.pem"},
				{Path: filepath.Join(stHome, "config.xml"), Name: "syncthing/config.xml"},
			}
			if cfg := v.ConfigFileUsed(); cfg != "" {
				files = append(files, backup.File{Path: cfg, Name: "settings.json"})
			}
			bs, err := backup.New(backup.Options{
				Dir:      dir,
				DB:       st.db.Bolt,
				Files:    files,
				Keep:     v.GetInt("backupKeep"),
				Interval: v.GetDuration("backupInterval"),
			})
			if err != nil {
				log.Printf("WARNING: backups off: %v", err)
			} else {
				backup.Default = bs
				go bs.Run(nil)
				log.Printf("Backups: every %s to %s (keeping %d)", v.GetDuration("backupInterval"), dir, v.GetInt("backupKeep"))
			}
		}

		go fbhttp.SweepStaleUploads(server.Root)

		handler, err := fbhttp.NewHandler(imageService, fileCache, uploadCache, st.Storage, server, assetsFs, syncService)
		if err != nil {
			return err
		}

		defer listener.Close()

		log.Println("Listening on", listener.Addr().String())
		srv := &http.Server{
			Handler:           handler,
			ReadHeaderTimeout: 60 * time.Second,
		}

		go func() {
			if err := srv.Serve(listener); !errors.Is(err, http.ErrServerClosed) {
				log.Fatalf("HTTP server error: %v", err)
			}

			log.Println("Stopped serving new connections.")
		}()

		sigc := make(chan os.Signal, 1)
		signal.Notify(sigc,
			os.Interrupt,
			syscall.SIGHUP,
			syscall.SIGINT,
			syscall.SIGTERM,
			syscall.SIGQUIT,
		)
		sig := <-sigc
		log.Println("Got signal:", sig)

		shutdownCtx, shutdownRelease := context.WithTimeout(context.Background(), 10*time.Second)
		defer shutdownRelease()

		if err := srv.Shutdown(shutdownCtx); err != nil {
			log.Fatalf("HTTP shutdown error: %v", err)
		}
		log.Println("Graceful shutdown complete.")

		return nil
	}, storeOptions{allowsNoDatabase: true}),
}

func getServerSettings(v *viper.Viper, st *storage.Storage) (*settings.Server, error) {
	server, err := st.Settings.GetServer()
	if err != nil {
		return nil, err
	}

	isSocketSet := false
	isAddrSet := false

	if v.IsSet("address") {
		server.Address = v.GetString("address")
		isAddrSet = true
	}

	if v.IsSet("log") {
		server.Log = v.GetString("log")
	}

	if v.IsSet("port") {
		server.Port = v.GetString("port")
		isAddrSet = true
	}

	if v.IsSet("cert") {
		server.TLSCert = v.GetString("cert")
		isAddrSet = true
	}

	if v.IsSet("key") {
		server.TLSKey = v.GetString("key")
		isAddrSet = true
	}

	if v.IsSet("root") {
		server.Root = v.GetString("root")
	}

	if v.IsSet("socket") {
		server.Socket = v.GetString("socket")
		isSocketSet = true
	}

	if v.IsSet("baseURL") {
		server.BaseURL = v.GetString("baseURL")
	}

	if v.IsSet("tokenExpirationTime") {
		server.TokenExpirationTime = v.GetString("tokenExpirationTime")
	}

	if v.IsSet("trustedProxies") {
		server.TrustedProxies = v.GetString("trustedProxies")
	}

	if v.IsSet("appsDir") {
		server.AppsDir = v.GetString("appsDir")
	}

	if v.IsSet("syncAddress") {
		server.SyncAddress = v.GetString("syncAddress")
	}

	if v.IsSet("disableThumbnails") {
		server.EnableThumbnails = !v.GetBool("disableThumbnails")
	}

	if v.IsSet("disablePreviewResize") {
		server.ResizePreview = !v.GetBool("disablePreviewResize")
	}

	if v.IsSet("disableTypeDetectionByHeader") {
		server.TypeDetectionByHeader = !v.GetBool("disableTypeDetectionByHeader")
	}

	if v.IsSet("disableImageResolutionCalc") {
		server.ImageResolutionCal = !v.GetBool("disableImageResolutionCalc")
	}

	if v.IsSet("disableExec") {
		server.EnableExec = !v.GetBool("disableExec")
	}

	if v.IsSet("followExternalSymlinks") {
		server.FollowExternalSymlinks = v.GetBool("followExternalSymlinks")
	}

	if isAddrSet && isSocketSet {
		return nil, errors.New("--socket flag cannot be used with --address, --port, --key nor --cert")
	}

	// Do not use saved Socket if address was manually set.
	if isAddrSet && server.Socket != "" {
		server.Socket = ""
	}

	if server.EnableExec {
		log.Println("WARNING: Command Runner feature enabled!")
		log.Println("WARNING: This feature has known security vulnerabilities and should not")
		log.Println("WARNING: you fully understand the risks involved. For more information")
		log.Println("WARNING: read https://github.com/filebrowser/filebrowser/issues/5199")
	}

	if server.FollowExternalSymlinks {
		log.Println("WARNING: Following external symlinks enabled!")
		log.Println("WARNING: Symlinks pointing outside a user's scope will be followed,")
		log.Println("WARNING: which can expose files outside that scope. Only enable this if")
		log.Println("WARNING: you fully understand and trust the contents of every user scope.")
	}

	if set, err := st.Settings.Get(); err == nil && set.Signup {
		scope := strings.TrimSpace(set.Defaults.Scope)
		scopeIsRoot := scope == "" || scope == "." || scope == "/"

		if !set.CreateUserDir && scopeIsRoot {
			log.Println("WARNING: Signup is enabled without createUserDir and the default scope is")
			log.Println("WARNING: the server root, so every self-registered user can read, modify and")
			log.Println("WARNING: delete all files File Browser serves, including other users' files.")
			log.Println("WARNING: Enable createUserDir, or set a default scope other than the root.")
		}
	}

	return server, nil
}

func setupLog(logMethod string) {
	switch logMethod {
	case "stdout":
		log.SetOutput(os.Stdout)
	case "stderr":
		log.SetOutput(os.Stderr)
	case "":
		log.SetOutput(io.Discard)
	default:
		log.SetOutput(&lumberjack.Logger{
			Filename:   logMethod,
			MaxSize:    100,
			MaxAge:     14,
			MaxBackups: 10,
		})
	}
}

func quickSetup(v *viper.Viper, s *storage.Storage) error {
	log.Println("Performing quick setup")

	set := &settings.Settings{
		Key:                   generateKey(),
		Signup:                false,
		HideLoginButton:       true,
		CreateUserDir:         false,
		MinimumPasswordLength: settings.DefaultMinimumPasswordLength,
		UserHomeBasePath:      settings.DefaultUsersHomeBasePath,
		Defaults: settings.UserDefaults{
			Scope:                 ".",
			Locale:                "pt-br",
			SingleClick:           false,
			RedirectAfterCopyMove: true,
			AceEditorTheme:        v.GetString("defaults.aceEditorTheme"),
			Perm: users.Permissions{
				Admin:    false,
				Execute:  true,
				Create:   true,
				Rename:   true,
				Modify:   true,
				Delete:   true,
				Share:    true,
				Download: true,
			},
		},
		AuthMethod: "",
		Branding:   settings.Branding{},
		Tus: settings.Tus{
			ChunkSize:  settings.DefaultTusChunkSize,
			RetryCount: settings.DefaultTusRetryCount,
		},
		Commands: nil,
		Shell:    nil,
		Rules:    nil,
	}

	var err error
	if v.GetBool("noauth") {
		set.AuthMethod = auth.MethodNoAuth
		err = s.Auth.Save(&auth.NoAuth{})
	} else {
		set.AuthMethod = auth.MethodJSONAuth
		err = s.Auth.Save(&auth.JSONAuth{})
	}
	if err != nil {
		return err
	}

	err = s.Settings.Save(set)
	if err != nil {
		return err
	}

	ser := &settings.Server{
		BaseURL:                v.GetString("baseURL"),
		Port:                   v.GetString("port"),
		Log:                    v.GetString("log"),
		TLSKey:                 v.GetString("key"),
		TLSCert:                v.GetString("cert"),
		Address:                v.GetString("address"),
		Root:                   v.GetString("root"),
		TokenExpirationTime:    v.GetString("tokenExpirationTime"),
		EnableThumbnails:       !v.GetBool("disableThumbnails"),
		ResizePreview:          !v.GetBool("disablePreviewResize"),
		EnableExec:             !v.GetBool("disableExec"),
		TypeDetectionByHeader:  !v.GetBool("disableTypeDetectionByHeader"),
		ImageResolutionCal:     !v.GetBool("disableImageResolutionCalc"),
		FollowExternalSymlinks: v.GetBool("followExternalSymlinks"),
		TrustedProxies:         v.GetString("trustedProxies"),
		SyncAddress:            v.GetString("syncAddress"),
	}

	err = s.Settings.SaveServer(ser)
	if err != nil {
		return err
	}

	username := v.GetString("username")
	password := v.GetString("password")

	if password == "" {
		var pwd string
		pwd, err = users.RandomPwd(set.MinimumPasswordLength)
		if err != nil {
			return err
		}

		log.Printf("User '%s' initialized with randomly generated password: %s\n", username, pwd)
		password, err = users.ValidateAndHashPwd(pwd, set.MinimumPasswordLength)
		if err != nil {
			return err
		}
	} else {
		password, err = users.HashIfPlain(password, set.MinimumPasswordLength)
		if err != nil {
			return err
		}
		log.Printf("User '%s' initialized with the given password\n", username)
	}

	if username == "" || password == "" {
		log.Fatal("username and password cannot be empty during quick setup")
	}

	user := &users.User{
		Username:     username,
		Password:     password,
		LockPassword: false,
	}

	set.Defaults.Apply(user)
	user.Perm.Admin = true

	return s.Users.Save(user)
}

// retrySync runs one of the sync engine's startup passes, again each minute
// while it fails: the engine may still be coming up.
func retrySync(what string, pass func(context.Context) error) {
	for {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		err := pass(ctx)
		cancel()
		if err == nil {
			return
		}
		log.Printf("WARNING: could not apply %s, trying again in a minute: %v", what, err)
		time.Sleep(time.Minute)
	}
}
