#!/usr/bin/env bash
# Builds the desktop app's Linux release bundle and packages it as an
# AppImage — Phase 6 (packaging); the portable alternative to the .deb from
# scripts/package-linux.sh (same bundle, same embedded Syncthing binary — see
# apps/apps/desktop/lib/src/sync/syncthing_binary.dart, which already looks for
# `data/syncthing` next to the executable in both formats).
#
# `appimagetool` is not vendored here (an external ~15 MB binary): this script
# downloads the official "continuous" build once
# (github.com/AppImage/appimagetool) and caches it under dist/tools/, outside
# version control (dist/ is already ignored). Delete it to refresh the cache.
#
# Usage: scripts/package-linux-appimage.sh
# Requires: flutter (Linux desktop enabled), curl, FUSE (/dev/fuse — used by
# appimagetool to mount its own AppImage; where FUSE is unavailable, export
# APPIMAGE_EXTRACT_AND_RUN=1 before running this script) and a Syncthing binary
# already built at dist/syncthing/linux-amd64/syncthing (run
# scripts/build-syncthing.sh first if it is missing).
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app_dir="$root_dir/apps/apps/desktop"
syncthing_bin="$root_dir/dist/syncthing/linux-amd64/syncthing"
version="$(grep '^version:' "$app_dir/pubspec.yaml" | awk '{print $2}')"
pkg_name="fbsync-desktop"
tools_dir="$root_dir/dist/tools"
appimagetool="$tools_dir/appimagetool"
appdir="$root_dir/dist/appimage/${pkg_name}.AppDir"
out_appimage="$root_dir/dist/${pkg_name}-${version}-x86_64.AppImage"

if [ ! -x "$syncthing_bin" ]; then
  echo "Syncthing binary not found at $syncthing_bin — run scripts/build-syncthing.sh first." >&2
  exit 1
fi

# Existing-but-stale is the failure the check above cannot see: the binary is
# there, so it passes, and nothing else ever looks at which patches went into
# it. The version string carries a hash of the patch set, so comparing it with
# what patches/syncthing/ produces today catches an added, removed or edited
# patch.
expected_st="$("$root_dir/scripts/build-syncthing.sh" --version)"
actual_st="$("$syncthing_bin" --version | awk '{print $2}')"
if [ "$actual_st" != "$expected_st" ]; then
  echo "Syncthing binary is $actual_st, but patches/syncthing/ now produces $expected_st." >&2
  echo "Run scripts/build-syncthing.sh again before packaging." >&2
  exit 1
fi


if [ ! -x "$appimagetool" ]; then
  echo "==> downloading appimagetool (official continuous build) to $appimagetool"
  mkdir -p "$tools_dir"
  curl -fL -o "$appimagetool" \
    "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage"
  chmod +x "$appimagetool"
fi

echo "==> flutter build linux --release --no-tree-shake-icons"
# --no-tree-shake-icons: see scripts/package-linux.sh / CLAUDE.md — the icon
# tree shaker dropped a glyph that was genuinely in use.
(cd "$app_dir" && flutter build linux --release --no-tree-shake-icons)

bundle="$app_dir/build/linux/x64/release/bundle"

echo "==> assembling the AppDir at $appdir"
rm -rf "$appdir"
mkdir -p "$appdir/usr/bin"

cp -a "$bundle/." "$appdir/usr/bin/"
cp "$syncthing_bin" "$appdir/usr/bin/data/syncthing"
chmod +x "$appdir/usr/bin/data/syncthing"

cp "$root_dir/apps/apps/mobile/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" \
  "$appdir/$pkg_name.png"

cat > "$appdir/$pkg_name.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=File Browser Sync
Comment=Sincronização de arquivos
Comment[en]=File synchronization
Exec=fbsync_desktop
Icon=$pkg_name
Terminal=false
Categories=Network;FileTransfer;
Actions=abrir;sair;

[Desktop Action abrir]
Name=Abrir
Name[en]=Open
Exec=fbsync_desktop

[Desktop Action sair]
Name=Sair (parar a sincronização)
Name[en]=Quit (stop syncing)
Exec=fbsync_desktop --quit
EOF

cat > "$appdir/AppRun" <<'EOF'
#!/bin/sh
HERE="$(dirname "$(readlink -f "${0}")")"
exec "$HERE/usr/bin/fbsync_desktop" "$@"
EOF
chmod +x "$appdir/AppRun"

echo "==> appimagetool"
mkdir -p "$root_dir/dist"
ARCH=x86_64 "$appimagetool" "$appdir" "$out_appimage"

echo "==> package written to: $out_appimage"
