#!/usr/bin/env bash
# Restores a File Browser Sync backup (produced by the server itself under
# Administration → Global settings → Backup, or one of the files in backups/
# next to compose.yaml) into the Docker volumes: the database, Syncthing's
# identity and config, and settings.json. The users' files are not part of a
# backup and are not touched.
#
# Before anything is overwritten, the volumes' current contents are saved to
# backups/pre-restore-<time>.tar.gz — restoring that file undoes a bad
# restore.
#
# Usage:
#   scripts/restore-backup.sh <backup.tar.gz>                 # the server, stopped and started again
#   scripts/restore-backup.sh <backup.tar.gz> --project NAME  # into NAME_database/NAME_config (a test copy; nothing is stopped)
#   --yes skips the confirmation
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
archive=""
project="file-browser-sync"
assume_yes=0
while [ $# -gt 0 ]; do
  case "$1" in
    --project) project="$2"; shift 2 ;;
    --yes) assume_yes=1; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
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

db_vol="${project}_database"
cfg_vol="${project}_config"
live=0
[ "$project" = "file-browser-sync" ] && live=1

echo "Backup:  $archive"
tar -xzf "$archive" -O manifest.json | sed 's/^/         /'; echo
echo "Target:  volumes $db_vol and $cfg_vol"
[ $live -eq 1 ] && echo "The server (file-browser-sync) will be stopped for the restore and started again."
if [ $assume_yes -ne 1 ]; then
  read -r -p "Restore? Type 'yes': " answer
  [ "$answer" = "yes" ] || { echo "cancelled"; exit 1; }
fi

docker volume create "$db_vol" >/dev/null
docker volume create "$cfg_vol" >/dev/null

if [ $live -eq 1 ]; then
  (cd "$root_dir" && docker compose stop)
fi

mkdir -p "$root_dir/backups"
# Same file names as a real backup, so restoring the safety copy undoes this
# operation. Nothing to keep when the volumes are new (a test copy, or a fresh
# machine).
safety="pre-restore-$(date +%Y%m%d-%H%M%S).tar.gz"
docker run --rm \
  -v "$db_vol:/database" -v "$cfg_vol:/config" -v "$root_dir/backups:/out" \
  busybox:musl sh -c "
    set -e
    [ -f /database/filebrowser.db ] || exit 0
    mkdir -p /tmp/s/syncthing
    cp /database/filebrowser.db /tmp/s/
    for f in cert.pem key.pem config.xml; do
      if [ -f /database/syncthing/\$f ]; then cp /database/syncthing/\$f /tmp/s/syncthing/; fi
    done
    if [ -f /config/settings.json ]; then cp /config/settings.json /tmp/s/; fi
    echo '{\"created\":\"pre-restore\",\"restore\":\"scripts/restore-backup.sh <this file>\"}' > /tmp/s/manifest.json
    cd /tmp/s && tar -czf /out/$safety .
    chown $(id -u):$(id -g) /out/$safety && chmod 600 /out/$safety
  "
[ -f "$root_dir/backups/$safety" ] && echo "Estado anterior salvo em backups/$safety"

# As root (new volumes belong to root), then handed to the container's
# user (UID/GID 1000).
docker run --rm \
  -v "$db_vol:/database" -v "$cfg_vol:/config" -v "$archive:/in/backup.tar.gz:ro" \
  busybox:musl sh -c '
    set -e
    mkdir -p /tmp/r
    tar -xzf /in/backup.tar.gz -C /tmp/r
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
    chown 1000:1000 /database /config /database/filebrowser.db
    if [ -d /database/syncthing ]; then chown -R 1000:1000 /database/syncthing; fi
    if [ -f /config/settings.json ]; then chown 1000:1000 /config/settings.json; fi
  '
echo "Restored."

if [ $live -eq 1 ]; then
  (cd "$root_dir" && docker compose start)
  echo "Server started again."
fi
