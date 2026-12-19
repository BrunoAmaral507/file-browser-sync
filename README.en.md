# File Browser Sync

[Português](README.md) · **English** · [Changelog](CHANGELOG.en.md) · [Security](SECURITY.en.md)

Your own file server, at home or on a server you rent: open your files in the
browser, and keep folders of your computer and phone in sync with it. It does
two things — **manage files and keep them in sync** — and tries to do both well,
with little memory and CPU.

Built on two open-source projects: [File Browser](https://github.com/filebrowser/filebrowser),
the base of the server and the web interface, and
[Syncthing](https://github.com/syncthing/syncthing), the sync engine. Credits and
licences under [Origins and licences](#origins-and-licences).

- **Your files stay files.** They live in ordinary folders on your disks, never
  inside a database. The same folders can be shared over Samba, backed up with
  any tool, or used by other programs at the same time.
- **The web** lets you browse, upload, preview, search and share — with people
  of the same server or with a public link.
- **The computer app** (Windows and Linux) keeps the folders you choose in sync
  both ways, in the background, sending only the parts of a file that changed.
- **The Android app** syncs **any folder of the phone you pick**, both ways — not
  just the camera — including big files that resume where they stopped.
- **Nothing gets lost by accident:** deleting goes to a Trash, overwriting keeps
  the old version, and a disk that goes missing pauses sync instead of being
  read as "everything was deleted".
- **One container** runs it all: the web, the API and the sync engine.

**Status: 1.0.** In daily use on a home server with Windows, Linux and Android
clients. It is a small project: keep a copy of your files outside it (see
*Backups* below) and report problems through the issue tracker. Security
reports: see [SECURITY.en.md](SECURITY.en.md).

---

## How it works

```
┌──────────────────────────────────────────────────────────────────┐
│  Server — a single container                                     │
│                                                                  │
│   filebrowser (Go + bbolt)  ──►  Syncthing (hidden sidecar)      │
│   web, API, quotas, versions     REST API on a unix socket       │
│                 │                                                │
│                 └──►  real files in /srv (disks under /mnt)      │
└──────────────────────────────────────────────────────────────────┘
        ▲                      ▲                        ▲
        │ HTTP                 │ Syncthing (P2P)        │ HTTP
     browser               desktop app               Android app
     (Vue 3)          (Flutter + local Syncthing)  (Flutter, polling)
```

**Syncthing** is the sync engine, and it stays out of sight: it is never
imported as a library, always run as a subprocess behind its local REST API.
None of its vocabulary (devices, folder IDs, indexes) reaches the user — the
product translates all of it into its own folders, devices, progress and
conflicts.

The **desktop app** runs its own Syncthing and syncs for real, peer to peer with
the server. The **Android app** runs no Syncthing: it syncs through the
product's own API (upload and polling, comparing snapshots), with the same
folder model and the same modes.

## Features

**Files (web)** — browse, upload (resumable, over tus), search, preview. Public
links with a password. Share a folder or a single file **with people and
groups**: whatever is shared with you shows up among your own files as an
ordinary folder, and counts against the quota of whoever shared it.

**Sync** — folders in three modes (two-way, send-only, receive-only). Device
pairing uses a short-lived opaque code: the real Device ID is never exposed.
Real transfer progress, conflict resolution, per-subfolder "don't download on
this computer", and **on-demand files** (only what you open gets downloaded).

**Versions and Trash** — every deletion goes to the Trash, including outside
synced folders. How much is kept is the administrator's policy (per file, by
age, by bytes, by percentage of the quota), not the folder's. Every destructive
write through the API archives first — and fails rather than overwriting
something it could not version.

**Quotas** — per user, enforced in the application and never by the filesystem.
Incoming data from Syncthing is checked **file by file before it downloads**: a
file that would not fit is refused, instead of blowing past the quota and
complaining afterwards.

**Administration** — users, groups, quotas, retention, an audit trail of every
sync mutation, alerts for unmounted disks, and a daily **automatic backup** (the
database, Syncthing's identity and the settings, with rotation — **not** the
users' files, which live on the disks and need a copy of their own).

**Apps** — desktop for Windows and Linux (tray icon, keeps syncing with the
window closed, starts with the system, bundled Syncthing, new-version notice and
in-app update) and Android (phone folders — syncing folders is all it does).
The server itself hands out the installers, on its Devices page.

**Guards against data loss** — a folder missing its `.stfolder` marker (an
external disk that went away) is paused rather than read as "everything was
deleted"; the disk monitor records it and tells the administrator.

## Running the server

Docker is all you need. `compose.yaml` uses the ready-made image from Docker Hub
([`brunoamaral507/file-browser-sync`](https://hub.docker.com/r/brunoamaral507/file-browser-sync),
linux/amd64):

```bash
docker compose up -d
docker compose logs -f
```

**To compile it yourself** instead of downloading, from this folder:
`docker build -t brunoamaral507/file-browser-sync:1.0.16 .` and then
`docker compose up -d` (about 3 minutes the first time; the frontend, the
backend and Syncthing are built inside Docker, at pinned versions — Node 24,
Go 1.26).

**To update:** change the version on the `image:` line of `compose.yaml`, then
`docker compose pull && docker compose up -d`.

The UI lives at **http://127.0.0.1:8880** (or the host's address on your
network).

**First sign-in:** the first boot creates an `admin` account with a random
password and prints it once in the log (`docker compose logs | grep -i
password`). Change it in the web UI right away. To choose them yourself, set
`FB_USERNAME`/`FB_PASSWORD` in `compose.yaml` *before* the first boot (at least
12 characters; afterwards they are ignored).

Everything the server keeps lives in plain folders under `./data`: the
settings, the database holding Syncthing's identity, and the users' files.
Point any of them at an external disk by editing the left-hand side of the
mount in `compose.yaml` (`/mnt/photos:/srv`, say), and set `TZ` there to the
zone your computers use — old versions and conflict copies are named after the
local time, so a different zone produces two names for the same version.

Those folders have to be writable by UID 1000, the user the image runs as. That
is already true when you deploy as the host's first account; otherwise run
`sudo chown -R 1000:1000 data` once.

### Backups

The server backs itself up every day to `./backups`: the database, Syncthing's
identity and the settings. **Not the users' files**: those live on your disks
and need a copy of their own (another disk, another machine). Point
`./backups` at **another** disk too — a backup on the disk that failed is not a
backup. Versions and the Trash protect against mistakes, not against a dead
disk.

### Putting it on the internet

Expose it **only over HTTPS**, through a reverse proxy (Nginx Proxy Manager,
Caddy, Traefik) or a tunnel (Cloudflare Tunnel). Then:

- Set `FB_TRUSTED_PROXIES` in `compose.yaml` to the proxy's address. Without
  it every visitor looks like the proxy, and the login rate limit becomes one
  bucket shared by everyone.
- Sync needs nothing else: when the sync port (22000) cannot be reached, the
  desktop app carries its sync connection inside the same HTTPS address.
  Opening 22000 on the router is optional (direct is a little faster), and the
  Android app never needs it: it only speaks HTTPS.
- The apps never fall back to plain `http://` on their own for a server outside
  your network, and they warn if you type `http://` for one.
- Leave sign-up off (the default) unless you want strangers creating accounts,
  and leave the command runner off (also the default).

## Getting the apps

The server hands out the installers on its **Devices** page, and the apps look
for new versions there: they never talk to anything but your server. To fill
that page, download the installers from this repository's **Releases** into
`dist/apps/`, next to `compose.yaml` (no restart needed):

| App | File |
|---|---|
| Android | `file-browser-sync-<version>.apk` |
| Windows | `File-Browser-Sync-<version>-setup.exe` |
| Linux | `file-browser-sync_<version>_amd64.deb` or `File-Browser-Sync-<version>-x86_64.AppImage` |

On Android, allow installing from your browser or file manager when asked, and
then "All files access" for the folders you sync. On Windows the installer is
per user and needs no administrator rights. Every later version is offered
inside the apps, one tap away.

## The apps

A Flutter workspace under `apps/` (a Dart native workspace, no Melos): shared
`packages/` plus `apps/desktop` (Windows and Linux) and `apps/mobile` (Android).

```bash
# the Syncthing binary the desktop app bundles
scripts/build-syncthing.sh                      # Linux
powershell -File scripts\build-syncthing.ps1    # Windows (builds in a Go container)

# packages
scripts/package-linux.sh                        # .deb
scripts/package-linux-appimage.sh               # AppImage
powershell -File scripts\package-windows.ps1    # .exe installer (Inno Setup)
cd apps/apps/mobile && flutter build apk --release

scripts/publish-apps.sh                         # publishes to dist/apps (served at /api/apps/)
```

One system dependency for the desktop app, because of the keychain:
`libsecret-1-dev` on Linux, the **ATL** component of Visual Studio on Windows.

The integration tests talk to a real server rather than a mock, so they are
skipped by default. To run them, point `FB_TEST_USER` and `FB_TEST_PASSWORD` at
an account on a server at `localhost:8880` and pass `--run-skipped`.

## Repository layout

```
server/             the server (Go + Vue 3), derived from File Browser — the web
                    UI, the API and this product's modules: sync/,
                    syncthingmgr/, quota/, grants/, groups/, sharing/,
                    retention/, backup/
third_party/
  syncthing/        Syncthing's source at tag v2.1.7, unmodified
patches/syncthing/  our Syncthing fixes, applied at build time only
apps/               the Flutter workspace: desktop (Windows/Linux) and Android
design/tokens/      the single source for the palette (generates the web's CSS
                    and the apps' Dart)
scripts/            binary builds, packaging, publishing, restore
docs/               architecture, roadmap, and one decision per file under
                    docs/decisoes/
Dockerfile          builds everything (frontend → backend → Syncthing → runtime)
compose.yaml        the complete server
```

Documentation: `docs/arquitetura.md` (the overall map), `docs/roadmap.md` (phases
and acceptance criteria), `docs/decisoes/` (context → decision → why → what was
rejected), plus `docs/PRODUCT.md`, `docs/DESIGN.md` and
`docs/PADROES_DO_PROJETO.md`. **Those documents are written in Portuguese**, as
is the product's user interface; the code and its comments are in English.

## Origins and licences

This is an independent project: building it fetches nothing from the
repositories it started from, and their later releases do not reach it unless
we bring them in on purpose. It does contain their code, deliberately so — the
details are in `NOTICE`:

- **`server/`** is derived from
  [File Browser](https://github.com/filebrowser/filebrowser) (**Apache-2.0**, see
  `server/LICENSE`), starting from its July 2026 state. The modifications
  are substantial: every sync, quota, versioning, sharing and group module, plus
  the reskinned interface.
- **`third_party/syncthing/`** is [Syncthing](https://github.com/syncthing/syncthing)
  at tag `v2.1.7`, **unmodified** (**MPL-2.0**, see
  `third_party/syncthing/LICENSE`), kept as a fixed copy. Our fixes live
  outside it as patches under `patches/syncthing/`, applied only while building —
  the resulting binary identifies itself as `v2.1.7+fbsync<N>g<hash>` (N patches,
  and which ones — the hash covers their contents). See `patches/syncthing/README.md`.
- Everything else (the Flutter apps, the scripts, the documentation, the design
  tokens) is this project's own code, released under the **Apache-2.0** in
  `LICENSE` at the root — the same licence filebrowser uses, so the whole
  repository answers to one permissive licence. The files under `third_party/syncthing/`
  keep their own MPL-2.0, as that licence requires.

"Levia" was this project's placeholder name before "File Browser Sync". Every
public identifier was renamed away from it: the Dart packages are
`fbsync_desktop` and `fbsync_mobile`, the binary and the `.deb` package are
`fbsync_desktop` and `fbsync-desktop`, and the app identity on both Windows and
Android is `io.github.brunoamaral507.filebrowsersync`. What still carries the old
abbreviation is internal and invisible: the shared packages `lv_ui`,
`lv_api_client` and `lv_sync_engine`, and the `Lv*` class prefix.

---

## Built with AI assistance

This project was built with the help of **Claude Opus 5.5**, Anthropic's AI
model, used for architecture design, implementation, testing and documentation.
The product decisions, the real-world testing and the final review are human.
