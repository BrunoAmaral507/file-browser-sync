#!/usr/bin/env bash
# Restores a File Browser Sync backup (produced by the server itself under
# Administration → Global settings → Backup, or one of the files in backups/
# next to compose.yaml) into the server's /database and /config, wherever
# compose.yaml mounts them from: the database, Syncthing's identity and config,
# and settings.json. The users' files are not part of a backup and are not
# touched.
#
# Before anything is overwritten, the current contents are saved to
# backups/pre-restore-<time>.tar.gz — restoring that file undoes a bad
# restore.
#
# Usage:
#   scripts/restore-backup.sh <backup.tar.gz>                 # the server, stopped and started again
#   scripts/restore-backup.sh <backup.tar.gz> --project NAME  # into the volumes NAME_database/NAME_config (a test copy; nothing is stopped)
#   --yes skips the confirmation
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
archive=""
project=""
assume_yes=0
while [ $# -gt 0 ]; do
  case "$1" in
    --project) project="$2"; shift 2 ;;
    --yes) assume_yes=1; shift ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) archive="$1"; shift ;;
  esac
done
[ -n "$archive" ] || { echo "usage: $0 <backup.tar.gz> [--project NAME] [--yes]" >&2; exit 2; }
[ -f "$archive" ] || { echo "error: $archive does not exist" >&2; exit 2; }
archive="$(cd "$(dirname "$archive")" && pwd)/$(basename "$archive")"

# A real backup: has the database and a manifest.
contents="$(tar -tzf "$archive")" || { echo "error: $archive is not a valid .tar.gz" >&2; exit 2; }
for need in filebrowser.db manifest.json; do
  grep -qx "$need" <<<"$contents" || { echo "error: $archive does not look like a backup ($need is missing)" >&2; exit 2; }
done

echo "Backup:  $archive"
tar -xzf "$archive" -O manifest.json | sed 's/^/         /'; echo
if [ -z "$project" ]; then
  echo "Target:  the server in $root_dir/compose.yaml"
  echo "The server will be stopped for the restore and started again."
else
  echo "Target:  volumes ${project}_database and ${project}_config"
fi
if [ $assume_yes -ne 1 ]; then
  read -r -p "Restore? Type 'yes': " answer
  [ "$answer" = "yes" ] || { echo "cancelled"; exit 1; }
fi

# Runs a shell script where /database and /config are the target's. For the
# server that is its own compose service, so the folders are the ones it really
# uses. Files go through stdin/stdout: no extra mounts, no permissions to match.
in_target() {
  if [ -z "$project" ]; then
    (cd "$root_dir" && docker compose run --rm --no-deps -T --entrypoint sh server -c "$1")
  else
    docker run --rm -i -v "${project}_database:/database" -v "${project}_config:/config" \
      busybox:musl sh -c "$1"
  fi
}

if [ -z "$project" ]; then
  (cd "$root_dir" && docker compose stop)
fi

mkdir -p "$root_dir/backups"
# Same file names as a real backup, so restoring the safety copy undoes this
# operation. Nothing to keep when there is no database yet (a test copy, or a
# fresh machine).
safety="$root_dir/backups/pre-restore-$(date +%Y%m%d-%H%M%S).tar.gz"
(umask 077 && in_target '
  set -e
  [ -f /database/filebrowser.db ] || exit 0
  mkdir -p /tmp/s/syncthing
  cp /database/filebrowser.db /tmp/s/
  for f in cert.pem key.pem config.xml; do
    if [ -f /database/syncthing/$f ]; then cp /database/syncthing/$f /tmp/s/syncthing/; fi
  done
  if [ -f /config/settings.json ]; then cp /config/settings.json /tmp/s/; fi
  echo "{\"created\":\"pre-restore\",\"restore\":\"scripts/restore-backup.sh <this file>\"}" > /tmp/s/manifest.json
  cd /tmp/s && tar -czf - *
' </dev/null >"$safety")
if [ -s "$safety" ]; then
  echo "Previous state saved in $safety"
else
  rm -f "$safety"
  echo "No database there yet: nothing to save first."
fi

in_target '
  set -e
  mkdir -p /tmp/r
  tar -xzf - -C /tmp/r
  cp /tmp/r/filebrowser.db /database/filebrowser.db
  chmod 640 /database/filebrowser.db
  if [ -d /tmp/r/syncthing ]; then
    mkdir -p /database/syncthing
    chmod 700 /database/syncthing
    for f in /tmp/r/syncthing/*; do
      cp "$f" /database/syncthing/
      chmod 600 "/database/syncthing/${f##*/}"
    done
  fi
  if [ -f /tmp/r/settings.json ]; then cp /tmp/r/settings.json /config/settings.json; fi
  # New volumes belong to root; the server runs as 1000 (and so does this,
  # when it runs as the service).
  if [ "$(id -u)" = 0 ]; then
    chown 1000:1000 /database /config /database/filebrowser.db
    if [ -d /database/syncthing ]; then chown -R 1000:1000 /database/syncthing; fi
    if [ -f /config/settings.json ]; then chown 1000:1000 /config/settings.json; fi
  fi
  cmp /tmp/r/filebrowser.db /database/filebrowser.db
' <"$archive"
echo "Restored."

if [ -z "$project" ]; then
  (cd "$root_dir" && docker compose up -d)
  echo "Server started again."
fi
