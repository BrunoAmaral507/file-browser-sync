# Changelog

[Português](CHANGELOG.md) · **English**

## 1.0.20 — 2026-12

Apps only (computer and Android). The server does not change.

- **Android**: signing in with a wrong address now tells you to check it. The items
  below are for the desktop app.
- **Buttons and text fields** now have the same height on every screen.
- **Sign-in screen**: fits the window even with error notices, no scrolling. With a
  wrong address, the message now tells you to check it.
- The section with your account's folders on **other devices** always starts
  folded.
- In the deleted-files notice, the **Restore** button is readable again.

## 1.0.19 — 2026-12

Apps only (computer and Android). The server does not change.

- **Android**: to sync a new folder, you choose its place on the server by
  **browsing the folders** instead of typing the path. Use one that already
  exists or create a new one right there.
- **Android**: each folder shows **where it is on the server**.
- **Folder renamed on the web**: the new address shows up by itself in both
  apps, within about a minute.

## 1.0.18 — 2026-12

Server (web), desktop app (Windows and Linux) and Android. A release of fixes:
worth updating everything.

- **Renaming or moving a synced folder** on the web no longer stops the sync:
  devices stay connected and download nothing again. The old name stays
  reserved while the folder is synced.
- **Android**: fixed several cases where syncing could lose or delete files (SD
  card swapped, conflict, refused upload, file edited during the sync). A
  failure now shows as an error, not as "Up to date".
- **Desktop app**: **Virtual files** and "Don't download to this
  computer" no longer delete anything on the server by mistake, and syncing
  comes back on its own if the engine stops.
- **Server**: an interrupted upload never damages the file it was replacing;
  paused folders also keep versions and Trash; restoring a backup works again.
- **Security**: "Can view" is enforced by the server, changing the password
  ends the other sessions, and a deleted account stops syncing.
- **Web**: uploading empty files works, the editor asks before leaving with
  unsaved text and no longer depends on an external site.

After changing the password, the apps ask you to sign in again.

## 1.0.17 — 2026-12

Server (web) only. The apps stay at 1.0.15.

- **Folder sizes** in the list show up faster: one request per opened folder
  (it used to be one per subfolder), and the server remembers sizes it has
  already worked out until something in them changes.
- While a size is being worked out, a **spinning circle** shows in place of
  the number.

## 1.0.16 — 2026-12

Server (web) only. The apps stay at 1.0.15.

- **Sync** on the web updates on its own, no F5: a folder added by the app
  shows up in the list within seconds, and what is left to sync (and the last
  change) follows the progress.

## 1.0.15 — 2026-12

Desktop app (Windows and Linux) and Android. The server stays at 1.0.12.

- **Trash** with thousands of items: scrolling no longer freezes the app, and
  **Empty trash** shows a notice while the server deletes, instead of leaving
  the whole list greyed out (desktop and Android).
- Desktop app: a folder just added shows what this computer is doing (for
  example, **Checking for changes**) instead of "Up to date" for the first seconds.
- Desktop app, **Add folder**: **Advanced options** open from the top down,
  without the options showing before their area opens.

## 1.0.14 — 2026-12

Desktop app only (Windows and Linux). The server stays at 1.0.12 and Android
at 1.0.13.

- **Add folder** fits the window without scrolling: **Mode** moved into
  **Advanced options** (the default is still **Send & receive**).
- The button that picks where the folder goes on the server is now
  **Choose location…**, with **Location:** beside it.

## 1.0.13 — 2026-12

Desktop app (Windows and Linux) and Android. The server stays at 1.0.12.

- Desktop app, **Add folder**: on the server you pick **where** the folder
  goes (**Location…**) and type its **name**, as in "Save as". It used to be a
  single path, which read as "the folder this one goes into". A folder that
  already holds synced ones (such as `Jogos/Online`) can be picked as the
  location; the new one sits beside them.
- Android: a **Trash** with many items opens fast (it builds only the rows on
  screen).

## 1.0.12 — 2026-12

Server (web) only. The apps stay at: desktop 1.0.11, Android 1.0.0.

- **Trash** with many items opens fast: it shows 200 at a time, with
  **Show more** at the end (it used to draw everything at once — with tens of
  thousands of files, the tab froze for seconds).
- Opening a folder of photos or videos on an external disk got faster: the
  server no longer opens each file just to learn its type when the extension
  already says it.

## 1.0.11 — 2026-12

Desktop app only (Windows and Linux).

- Tray icon: the yellow **Connecting to the server…** right after the app
  opens clears within seconds (it checks again every 10 s in that state,
  instead of every minute).

## 1.0.10 — 2026-12

Desktop app only (Windows and Linux).

- Folder stopped on this computer: the card says **why** instead of "Up to
  date" or just "Error" — for example, little free space on the system disk,
  where the app keeps its sync index.

## 1.0.9 — 2026-12

Desktop app only (Windows and Linux).

- The window no longer gets smaller than **1000 × 800** (was 900 × 640), so
  **Add folder** fits whole, advanced options included, without scrolling.
- On screens shorter than that, the dialog always shows its scrollbar, a sign
  that more options sit below.

## 1.0.8 — 2026-12

Server (web) and desktop app.

- The web and the desktop app show **folder sizes**, not only file sizes. On
  the web each folder is measured when it shows up (two at a time); past 8 s
  the number gets a "+".
- Web on a computer: clicking the selected folder again deselects it.
- Web on a phone: the empty selection circle no longer stays stuck on a folder
  after deselecting or swiping.

## 1.0.7 — 2026-12

Desktop app only (Windows and Linux).

- Conflict of a file deleted afterwards: the buttons now read **Leave it
  deleted** (the copy goes to the Trash) and **Restore the copy**, and
  **Resolve all → newest** leaves it deleted instead of skipping it.

## 1.0.6 — 2026-12

Desktop app only (Windows and Linux).

- Conflicts: a **Resolve all** button, to keep the newest version of each, the
  ones edited on this computer or the ones edited elsewhere. A conflict whose
  origin can't be told is left for the person to choose.

## 1.0.5 — 2026-12

Desktop app only (Windows and Linux).

- The progress bar picks up where it was after leaving the Sync tab and coming
  back; before, it started again from zero.

## 1.0.4 — 2026-12

Desktop app only (Windows and Linux); the server stays at 1.0.3 and Android at
1.0.0.

- After the server is reinstalled (same address, new identity) the app pairs
  again on its own. Before, it skipped pairing, the server rejected the
  computer and nothing was uploaded.
- When the computer cannot reach the server, the folder says "Not connected to
  the server" instead of "Up to date".

## 1.0.3 — 2026-12

Server and web only; the apps stay at 1.0.0.

- The user's initial in the header circle is centred (it sat a little high).
- Changelog and security policy in Portuguese by default, with English
  versions.

## 1.0.2 — 2026-12

Server and web only; the apps stay at 1.0.0.

- New-user form shows the folder that will be created (e.g.
  `/filebrowser-sync/ana`) instead of a generic "will be generated".
- `filebrowser config set --userHomeBasePath <folder>` sets where generated
  user folders go (before, only the web admin could change it).

## 1.0.1 — 2026-12

Server and web only; the apps stay at 1.0.0.

- Creating a user asks for the password twice, and refuses to save while the
  two differ.
- Per-user rules: the button is now "Criar regra" ("Create rule"), lined up
  with the rules above it, and on a phone each rule wraps instead of pushing
  its delete button off the card.
- `compose.yaml` uses the published image (`brunoamaral507/file-browser-sync`)
  instead of compiling; README in Portuguese by default (`README.en.md` in
  English).

## 1.0.0 — 2026-12

The first release meant for people other than its author. Server, Windows
desktop app 1.0.0, Linux desktop app 1.0.0 and Android app 1.0.0.

**Security**
- Server and Syncthing built with Go 1.26.11, Go and web dependencies updated:
  `govulncheck` reports nothing reachable, `pnpm audit` one low-severity item.
- Syncthing updated from 2.1.3 to 2.1.7 (fixes in receive-only folders,
  protocol message validation, the database); this project's two patches
  carried over unchanged.
- The apps no longer fall back to plain `http://` on their own when `https://`
  fails for a server outside the local network (someone in between could force
  it and read the password). Typing `http://` for such a server shows a warning
  on the login screen.

**Android**
- Big files: resumable uploads that continue where they stopped (closing the
  app, losing the network, the screen turning off), with a progress
  notification and a "sync finished" notice.
- Opening the app syncs at once; an upload running in the background is taken
  over by the app.
- A file deleted or changed while being sent stops the upload in about a second,
  without an error.
- Copying into a folder writes under a hidden name and renames at the end, so
  closing the app mid-copy never leaves a cut file to be sent. Leftovers are
  cleaned up on their own.
- Download progress for app updates.

**Desktop**
- Syncs through the server's HTTPS address when the sync port is not reachable
  (no router configuration needed).
- Shows the app version on the Account tab.

**Web**
- The header logo leads back to Files; on a phone a house icon does it, and the
  logo moves to the top of the side menu.
- Phone: the side menu slides in smoothly and closes at once; no grey tap box
  and no button left lit after a tap.
- At the top of Files the lone house crumb is gone, and "Novo" lines up with
  the cards.
- Mosaic view no longer cuts folder names short on wide monitors.

**Docs**
- README: first sign-in, backups, putting the server on the internet, getting
  the apps. `SECURITY.md` for private vulnerability reports.

Earlier versions (0.x) were development builds; their history is in the git
log and in `docs/`.
