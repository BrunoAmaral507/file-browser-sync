#!/usr/bin/env bash
# Builds the desktop app's Linux release bundle and packages it as a .deb —
# Phase 6 (packaging). Bundles the Syncthing binary alongside the app
# (see apps/apps/desktop/lib/src/sync/syncthing_binary.dart), so a real
# install needs no separate Syncthing setup, unlike the Phase 3 dev workflow.
#
# Usage: scripts/package-linux.sh
# Requires: flutter (Linux desktop enabled), dpkg-deb, and a Syncthing binary
# already built at dist/syncthing/linux-amd64/syncthing (run
# scripts/build-syncthing.sh first if it's missing).
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
app_dir="$root_dir/apps/apps/desktop"
syncthing_bin="$root_dir/dist/syncthing/linux-amd64/syncthing"
version="$(grep '^version:' "$app_dir/pubspec.yaml" | awk '{print $2}')"
pkg_name="fbsync-desktop"
arch="amd64"
staging="$root_dir/dist/deb/${pkg_name}_${version}_${arch}"
out_deb="$root_dir/dist/${pkg_name}_${version}_${arch}.deb"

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


echo "==> flutter build linux --release --no-tree-shake-icons"
# --no-tree-shake-icons: confirmed on this app that the icon tree shaker can
# drop a glyph that's genuinely used (Icons.account_circle vanished from a
# real device's rendered UI while structurally-identical Icons.folder/sync/
# history right next to it survived) — see CLAUDE.md.
(cd "$app_dir" && flutter build linux --release --no-tree-shake-icons)

bundle="$app_dir/build/linux/x64/release/bundle"

echo "==> staging the package tree at $staging"
rm -rf "$staging"
mkdir -p \
  "$staging/DEBIAN" \
  "$staging/opt/$pkg_name" \
  "$staging/usr/bin" \
  "$staging/usr/share/applications" \
  "$staging/usr/share/icons/hicolor/192x192/apps"

cp -a "$bundle/." "$staging/opt/$pkg_name/"
cp "$syncthing_bin" "$staging/opt/$pkg_name/data/syncthing"
chmod +x "$staging/opt/$pkg_name/data/syncthing"

ln -sf "/opt/$pkg_name/fbsync_desktop" "$staging/usr/bin/$pkg_name"

cp "$root_dir/apps/apps/mobile/android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" \
  "$staging/usr/share/icons/hicolor/192x192/apps/$pkg_name.png"

cat > "$staging/usr/share/applications/$pkg_name.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=File Browser Sync
Comment=Sincronização de arquivos
Comment[en]=File synchronization
Exec=/usr/bin/$pkg_name
Icon=$pkg_name
Terminal=false
Categories=Network;FileTransfer;
Actions=abrir;sair;

[Desktop Action abrir]
Name=Abrir
Name[en]=Open
Exec=/usr/bin/$pkg_name

[Desktop Action sair]
Name=Sair (parar a sincronização)
Name[en]=Quit (stop syncing)
Exec=/usr/bin/$pkg_name --quit
EOF

# Depends: sem isso o dpkg instala e o app morre no primeiro start com
# "libgtk-3.so.0: cannot open shared object file" — num desktop comum as duas
# ja estao la, num sistema enxuto nao. libgtk-3-0 tambem casa o libgtk-3-0t64
# do Ubuntu 24.04 (ele declara Provides), e o resto vem por tabela.
cat > "$staging/DEBIAN/control" <<EOF
Package: $pkg_name
Version: $version
Architecture: $arch
Depends: libgtk-3-0, libsecret-1-0
Maintainer: File Browser Sync Project <noreply@localhost>
Description: File Browser Sync desktop client
 Sign in to a File Browser Sync server, browse your files and keep folders in
 sync through a local Syncthing engine bundled with this package.
EOF

echo "==> dpkg-deb --build"
mkdir -p "$root_dir/dist"
dpkg-deb --build --root-owner-group "$staging" "$out_deb"

echo "==> package written to: $out_deb"
