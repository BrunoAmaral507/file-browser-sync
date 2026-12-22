#!/usr/bin/env bash
# Copies the newest installers into dist/apps/, which the server offers to
# signed-in users on the Devices page (GET /api/apps/ — compose.yaml mounts the
# folder read-only at /apps, FB_APPS_DIR). Run it after
# scripts/package-linux.sh, scripts/package-linux-appimage.sh,
# scripts/package-windows.ps1 (on a Windows machine) and
# `flutter build apk --release` in apps/apps/mobile. It takes effect right
# away: the server reads the folder on every request, with no restart.
#
# Usage: scripts/publish-apps.sh
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="$root_dir/dist/apps"

# The version of each package comes from the package's own file name, never
# from the pubspec: the three desktop artifacts are built on different
# machines (the .exe only on Windows, the .deb and the AppImage only on
# Linux), so on any one run some of them are older than the pubspec. Naming
# them all after the pubspec published the 0.3.7 Linux build as "0.3.8" —
# and the update notice compares the published name with the running
# version, so those users would be offered an update that installs the same
# version they already have, for ever.
version_of() { # <path> <regex with one capture group>
  printf '%s' "$(basename "$1")" | sed -nE "s/$2/\1/p"
}

newest() { ls -t "$@" 2>/dev/null | head -1 || true; }

deb="$(newest "$root_dir"/dist/fbsync-desktop_*_amd64.deb)"
appimage="$(newest "$root_dir"/dist/fbsync-desktop-*-x86_64.AppImage)"
# This one already comes out of scripts/package-windows.ps1 under its final
# name, version included — which is where LvInstaller.version reads it from.
setup="$(newest "$root_dir"/dist/File-Browser-Sync-*-setup.exe)"
apk="$root_dir/apps/apps/mobile/build/app/outputs/flutter-apk/app-release.apk"

# The APK has to carry the identity users already have. Without
# apps/apps/mobile/android/key.properties, `flutter build apk --release` does
# NOT fail: it signs with the debug key, and Android refuses to install that
# over the published app. It is the one artifact whose signature cannot be
# fixed after the fact, and the check used to live only in someone's memory.
# An APK that does not verify is simply not published -- and this runs BEFORE
# the removals below, so the one already on the Devices page stays there
# (the same mistake that once made the Windows installer disappear).
# The fingerprint is the release certificate's, public by nature; see
# docs/publicar-na-play-store.md.
release_cert_sha256=a751bfdb2dca1410c5bb98ecda1dd256b7e2461c6d13d17da08fbc54b278fb42
apksigner_path() {
  if command -v apksigner >/dev/null 2>&1; then command -v apksigner; return; fi
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}" found found_last=""
  # Globs that match nothing come through literally, hence the -f; the last
  # match wins, which is the newest build-tools (any version can verify).
  for found in "$sdk"/build-tools/*/apksigner "$sdk"/build-tools/*/apksigner.bat; do
    if [ -f "$found" ]; then found_last="$found"; fi
  done
  printf '%s' "$found_last"
}
if [ -f "$apk" ]; then
  signer="$(apksigner_path || true)"
  if [ -z "$signer" ]; then
    echo "error: apksigner not found (Android SDK build-tools): the APK's signature cannot be checked, so it is NOT published." >&2
    echo "       Set ANDROID_HOME, or check it by hand: apksigner verify --print-certs \"$apk\"" >&2
    apk=""
  elif ! "$signer" verify --print-certs "$apk" 2>/dev/null | grep -qi "SHA-256 digest: $release_cert_sha256"; then
    echo "error: that APK is not signed with the release key, so it is NOT published." >&2
    echo "       Expected SHA-256 $release_cert_sha256." >&2
    echo "       Check apps/apps/mobile/android/key.properties and build again -- a debug-signed APK cannot install over the published one." >&2
    apk=""
  fi
fi
# Its own version, for the same reason as the packages above.
if [ -f "$apk" ]; then
  mobile_version="$("$(dirname "$signer")/aapt2" dump badging "$apk" | sed -nE "s/^package:.* versionName='([^']+)'.*/\1/p")" || true
  if [ -z "$mobile_version" ]; then
    echo "error: could not read the APK's own version (aapt2, next to $signer), so it is NOT published." >&2
    apk=""
  fi
fi

mkdir -p "$out"
# An older version must not linger beside the new one — but only for the
# kinds this run actually has a replacement for. Deleting one it cannot
# replace is how the Windows installer disappeared from the Devices page in
# 0.3.7: this script runs on Linux, where package-windows.ps1 never ran, and
# the .exe it removed had to be put back by hand.
# An `if`, not `[ -n "$1" ] && rm …`: under `set -e` a function whose last
# command is a failed test returns non-zero and kills the whole script —
# which is how a first attempt at this deleted the .deb and the AppImage and
# then died before copying anything back.
replace() {
  if [ -n "$1" ]; then rm -f "$out"/*."$2"; fi
}
replace "$deb" deb
replace "$appimage" AppImage
replace "$setup" exe
if [ -f "$apk" ]; then rm -f "$out"/*.apk; fi

published=0
if [ -n "$deb" ]; then
  cp "$deb" "$out/file-browser-sync_$(version_of "$deb" '.*_(.+)_amd64\.deb')_amd64.deb"
  published=$((published + 1))
else
  echo "warning: no .deb in dist/ (run scripts/package-linux.sh)" >&2
fi
if [ -n "$appimage" ]; then
  cp "$appimage" "$out/File-Browser-Sync-$(version_of "$appimage" '.*-(.+)-x86_64\.AppImage')-x86_64.AppImage"
  published=$((published + 1))
else
  echo "warning: no AppImage in dist/ (run scripts/package-linux-appimage.sh)" >&2
fi
if [ -n "$setup" ]; then
  cp "$setup" "$out/$(basename "$setup")"
  published=$((published + 1))
else
  # No warning here: the Windows installer can only be produced on a Windows
  # machine, so running this script on Linux simply will not have one.
  echo "note: no Windows installer in dist/ (scripts/package-windows.ps1, on Windows)" >&2
fi
if [ -f "$apk" ]; then
  cp "$apk" "$out/file-browser-sync-${mobile_version}.apk"
  published=$((published + 1))
else
  echo "warning: no release APK (run flutter build apk --release in apps/apps/mobile)" >&2
fi

echo "==> $published installer(s) in $out:"
ls -la "$out"
