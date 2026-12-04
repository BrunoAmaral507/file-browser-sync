package settings

import (
	"crypto/rand"
	"io/fs"
	"log"
	"strings"
	"time"

	"github.com/brunoamaral507/file-browser-sync/server/retention"
	"github.com/brunoamaral507/file-browser-sync/server/rules"
)

const DefaultUsersHomeBasePath = "/users"
const DefaultLogoutPage = "/login"
const DefaultMinimumPasswordLength = 12
const DefaultFileMode = 0640
const DefaultDirMode = 0750

// AuthMethod describes an authentication method.
type AuthMethod string

// Settings contain the main settings of the application.
type Settings struct {
	Key                   []byte              `json:"key"`
	Signup                bool                `json:"signup"`
	HideLoginButton       bool                `json:"hideLoginButton"`
	CreateUserDir         bool                `json:"createUserDir"`
	UserHomeBasePath      string              `json:"userHomeBasePath"`
	Defaults              UserDefaults        `json:"defaults"`
	AuthMethod            AuthMethod          `json:"authMethod"`
	LogoutPage            string              `json:"logoutPage"`
	Branding              Branding            `json:"branding"`
	Tus                   Tus                 `json:"tus"`
	Commands              map[string][]string `json:"commands"`
	Shell                 []string            `json:"shell"`
	Rules                 []rules.Rule        `json:"rules"`
	MinimumPasswordLength uint                `json:"minimumPasswordLength"`
	FileMode              fs.FileMode         `json:"fileMode"`
	DirMode               fs.FileMode         `json:"dirMode"`
	HideDotfiles          bool                `json:"hideDotfiles"`

	// VersionRetention is the instance-wide limit on old versions of synced
	// files (and the deleted files kept among them). Nil — every settings
	// record saved before it existed — means retention.Default().
	VersionRetention *retention.Policy `json:"versionRetention,omitempty"`
}

// GetRules implements rules.Provider.
func (s *Settings) GetRules() []rules.Rule {
	return s.Rules
}

// Server specific settings.
type Server struct {
	Root                   string `json:"root"`
	BaseURL                string `json:"baseURL"`
	Socket                 string `json:"socket"`
	TLSKey                 string `json:"tlsKey"`
	TLSCert                string `json:"tlsCert"`
	Port                   string `json:"port"`
	Address                string `json:"address"`
	Log                    string `json:"log"`
	EnableThumbnails       bool   `json:"enableThumbnails"`
	ResizePreview          bool   `json:"resizePreview"`
	EnableExec             bool   `json:"enableExec"`
	TypeDetectionByHeader  bool   `json:"typeDetectionByHeader"`
	ImageResolutionCal     bool   `json:"imageResolutionCalculation"`
	AuthHook               string `json:"authHook"`
	TokenExpirationTime    string `json:"tokenExpirationTime"`
	FollowExternalSymlinks bool   `json:"followExternalSymlinks"`
	// TrustedProxies lists the reverse proxies (comma-separated IPs/CIDRs)
	// whose X-Forwarded-For / X-Real-Ip headers are believed. Empty (the
	// default) means those headers are ignored and the TCP peer is the
	// client — see fbhttp.clientIP.
	TrustedProxies string `json:"trustedProxies"`
	// AppsDir holds the desktop/Android installers offered to logged-in
	// users (GET /api/apps); empty offers none. See fbhttp.appsHandler.
	AppsDir string `json:"appsDir"`

	// SyncAddress is what a device should dial for sync when that is not the
	// host the API answers on. The app otherwise pairs the host the user
	// typed with SyncListenPort, which is right until something in front of
	// the API carries HTTP and nothing else: behind a CDN (Cloudflare's
	// proxy) or an HTTP-only tunnel, the API's name resolves to that
	// proxy, which has no Syncthing — so the app dials a host that will
	// never answer, and with global discovery and the public relays off
	// (the default) the two sides never find each other. No error reaches
	// the screen; sync simply never connects.
	//
	// A host ("casa.exemplo.br", an IP, a bracketed IPv6) takes
	// SyncListenPort; "host:port" and a full "tcp://host:port" are used as
	// given. Empty (the default) keeps the old behaviour.
	SyncAddress string `json:"syncAddress"`

	// CaseInsensitiveFs is detected from Root at startup rather than
	// configured, and tells the rule checker to match paths case-insensitively.
	// It is never persisted.
	CaseInsensitiveFs bool `json:"-"`
}

// Clean cleans any variables that might need cleaning.
func (s *Server) Clean() {
	s.BaseURL = strings.TrimSuffix(s.BaseURL, "/")
}

func (s *Server) GetTokenExpirationTime(fallback time.Duration) time.Duration {
	if s.TokenExpirationTime == "" {
		return fallback
	}

	duration, err := time.ParseDuration(s.TokenExpirationTime)
	if err != nil {
		log.Printf("[WARN] Failed to parse tokenExpirationTime: %v", err)
		return fallback
	}
	return duration
}

// GenerateKey generates a key of 512 bits.
func GenerateKey() ([]byte, error) {
	b := make([]byte, 64)
	_, err := rand.Read(b)
	// Note that err == nil only if we read len(b) bytes.
	if err != nil {
		return nil, err
	}

	return b, nil
}
