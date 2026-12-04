#!/usr/bin/env bash
# Every fast test of the project, in one go: run it before every release,
# whatever part changed, so an old bug fixed elsewhere cannot come back unseen.
#
#   scripts/test-all.sh               ~8 min
#   scripts/test-all.sh --integracao  ~25 min: also the integration suites
#   scripts/test-all.sh --linux       ~15 min: only the desktop app, on Linux
#
# Needs Docker and Flutter. Go and Node run inside containers (same versions as
# the Dockerfile). --integracao builds the server image and starts a throwaway
# copy of it on other ports (web 18880, sync 22100) with accounts made up for
# the run — the server on 8880 and its data are never touched — runs the
# @Skip suites of the apps and lv_api_client against it, and removes it.
# --linux runs the desktop app's tests and integration suites inside the Linux
# build image (scripts/linux-builder.Dockerfile), against the same throwaway
# server: how the Linux app is tested from this Windows machine.
# The Android emulator checks are not here: they are driven by hand.
set -uo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
export MSYS_NO_PATHCONV=1 # Git Bash on Windows would rewrite /w paths
INTEGRATION=0 LINUX=0
case ${1:-} in
  --integracao) INTEGRATION=1 ;;
  --linux) LINUX=1 ;;
esac
LOG=$(mktemp -d)
declare -a RESULTS=()
FAILED=0

step() { # step <name> <command...>
  local name=$1; shift
  printf '\n== %s\n' "$name"
  local start=$SECONDS
  if "$@" >"$LOG/$name.log" 2>&1; then
    RESULTS+=("ok    $name ($((SECONDS - start)) s)")
  else
    RESULTS+=("FAIL  $name ($((SECONDS - start)) s) — $LOG/$name.log")
    FAILED=1
    tail -25 "$LOG/$name.log"
  fi
}

# The sync tests start a real Syncthing from dist/; without it they are skipped
# without a word, which would make this whole run look greener than it is.
st=dist/syncthing/linux-amd64/syncthing
if [[ ! -f $st ]]; then
  echo "Missing $st — build it first: scripts/build-syncthing.sh (or in a golang container)." >&2
  exit 2
fi

go_tests() {
  docker run --rm -v "$ROOT:/w" -w /w/server golang:1.26 go test -v ./... >"$LOG/go-verbose.log" 2>&1
  local rc=$?
  grep -E '^(--- FAIL|FAIL|ok|panic)' "$LOG/go-verbose.log"
  local skips
  skips=$(grep -c -- '--- SKIP' "$LOG/go-verbose.log")
  echo "skipped: $skips"
  [[ $rc -eq 0 ]] && grep -q -- '--- PASS: TestEngine' "$LOG/go-verbose.log" # real Syncthing ran
}

web_tests() {
  # node_modules and the pnpm store stay inside the container (anonymous volume):
  # nothing is written to the checkout.
  docker run --rm -v "$ROOT/server/frontend:/w" -v /w/node_modules -w /w node:24 sh -c \
    'corepack enable >/dev/null && pnpm install --frozen-lockfile --store-dir /tmp/pnpm-store >/dev/null &&
     pnpm run lint && pnpm run typecheck && pnpm run test'
}

syncthing_patches() {
  docker run --rm -v "$ROOT:/w" -w /w -e GOTOOLCHAIN=auto golang:1.26 bash scripts/build-syncthing.sh --check
}

flutter_tests() { # flutter_tests <dir> [analyze]
  (cd "$ROOT/apps/$1" && { [[ ${2:-} != analyze ]] || flutter analyze; } && flutter test)
}

if [[ $LINUX == 0 ]]; then
  step servidor-go       go_tests
  step web               web_tests
  step syncthing-patches syncthing_patches
  step lv_api_client     flutter_tests packages/lv_api_client
  step lv_sync_engine    flutter_tests packages/lv_sync_engine
  step desktop           flutter_tests apps/desktop analyze
  step android           flutter_tests apps/mobile analyze
fi

# --- Integration, against a throwaway server -------------------------------
IMG=file-browser-sync:teste
CT=fbsync-teste
WEB=18880
SYNC=22100
VOLS=(fbsync-teste-config fbsync-teste-database fbsync-teste-srv)
# The server gets a network of its own: on one shared with the Linux test
# container, Syncthing's LAN discovery finds it directly and the tunnel suite
# no longer tests the route it means to.
NET=fbsync-teste-net
DESKTOP_SUITES=(test/session_provider_test.dart test/sync_coordinator_test.dart
  test/main_shutdown_test.dart test/on_demand_integration_test.dart
  test/transfer_progress_integration_test.dart
  test/shared_sync_integration_test.dart test/sync_tunnel_integration_test.dart)

teardown() {
  docker rm -f "$CT" >/dev/null 2>&1
  docker volume rm "${VOLS[@]}" >/dev/null 2>&1
  docker network rm "$NET" >/dev/null 2>&1
  rm -f "$LOG/pw.txt"
}

start_server() {
  docker build -q -t "$IMG" . || return 1
  teardown # a run killed halfway leaves its container and volumes behind
  head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24 >"$LOG/pw.txt"
  local pw hash token user
  pw=$(cat "$LOG/pw.txt")
  hash=$(docker run --rm --entrypoint /bin/filebrowser "$IMG" hash "$pw") || return 1
  docker network create "$NET" >/dev/null || return 1
  docker run -d --name "$CT" --network "$NET" -p "$WEB:80" -p "$SYNC:$SYNC/tcp" -p "$SYNC:$SYNC/udp" \
    -v "${VOLS[0]}:/config" -v "${VOLS[1]}:/database" -v "${VOLS[2]}:/srv" \
    -e FB_USERNAME=admin -e "FB_PASSWORD=$hash" -e "FB_SYNC_PORT=$SYNC" \
    -e TZ=America/Sao_Paulo --security-opt no-new-privileges:true --cap-drop ALL \
    "$IMG" >/dev/null || return 1
  for _ in $(seq 60); do
    [[ $(docker inspect -f '{{.State.Health.Status}}' "$CT") == healthy ]] && break
    sleep 2
  done
  if [[ $(docker inspect -f '{{.State.Health.Status}}' "$CT") != healthy ]]; then
    docker logs "$CT" 2>&1 | tail -20
    return 1
  fi
  token=$(curl -sf "http://127.0.0.1:$WEB/api/login" \
    -d '{"username":"admin","password":"'"$pw"'"}') || return 1
  for user in zzdono zzconv; do
    curl -sf "http://127.0.0.1:$WEB/api/users" -H "X-Auth: $token" -d '{
      "what":"user","which":[],"current_password":"'"$pw"'",
      "data":{"username":"'"$user"'","password":"'"$pw"'","scope":"/users/'"$user"'",
        "locale":"pt-br","perm":{"create":true,"rename":true,"modify":true,
        "delete":true,"share":true,"download":true}}}' || return 1
  done
  echo "server up on $WEB; users admin, zzdono, zzconv"
}

integration() { # integration <dir> <test files...>
  local dir=$1; shift
  local pw pwf
  pw=$(cat "$LOG/pw.txt")
  pwf=$(cygpath -m "$LOG/pw.txt" 2>/dev/null || echo "$LOG/pw.txt") # Dart on Windows wants C:/...
  (cd "$ROOT/apps/$dir" && env FB_TEST_SERVER="http://127.0.0.1:$WEB" \
    FB_TEST_USER=admin FB_TEST_PASSWORD="$pw" \
    LV_OD_USER=zzdono LV_OD_PASSWORD="$pw" LV_OD_PASSWORD_FILE="$pwf" \
    LV_OWNER_USER=zzdono LV_OWNER_PASSWORD_FILE="$pwf" \
    LV_GUEST_USER=zzconv LV_GUEST_PASSWORD_FILE="$pwf" \
    flutter test --concurrency=1 --run-skipped "$@") # one at a time: they share the server and accounts
}

linux_desktop() {
  docker build -q -t fbsync-linux-builder -f scripts/linux-builder.Dockerfile scripts >/dev/null || return 1
  # Copied inside, like the package build: tests in place would leave Linux
  # paths in apps/.dart_tool. The server is reached through the host's
  # published ports (see NET).
  docker run --rm --add-host host.docker.internal:host-gateway -v "$ROOT:/repo:ro" -e "PW=$(cat "$LOG/pw.txt")" \
    fbsync-linux-builder bash -c '
    rsync -a --exclude "/apps/**/build/" --exclude .dart_tool --exclude "/dist/*.*" \
      --exclude /server/frontend/node_modules /repo/ /src/ &&
    printf %s "$PW" >/tmp/pw && cd /src/apps/apps/desktop &&
    flutter test &&
    env FB_TEST_SERVER=http://host.docker.internal:'"$WEB"' FB_TEST_USER=admin FB_TEST_PASSWORD="$PW" \
      LV_OD_USER=zzdono LV_OD_PASSWORD="$PW" LV_OD_PASSWORD_FILE=/tmp/pw \
      LV_OWNER_USER=zzdono LV_OWNER_PASSWORD_FILE=/tmp/pw \
      LV_GUEST_USER=zzconv LV_GUEST_PASSWORD_FILE=/tmp/pw \
      flutter test --concurrency=1 --run-skipped '"${DESKTOP_SUITES[*]}"
}

if [[ $INTEGRATION == 1 || $LINUX == 1 ]]; then
  trap teardown EXIT
  step servidor-teste start_server
fi
if [[ $LINUX == 1 && $FAILED == 0 ]]; then
  step desktop-linux linux_desktop
fi
if [[ $INTEGRATION == 1 ]]; then
  if [[ $FAILED == 0 ]]; then
    step api-integracao integration packages/lv_api_client test/integration_test.dart
    step desktop-integracao integration apps/desktop "${DESKTOP_SUITES[@]}"
    step android-integracao integration apps/mobile \
      test/session_provider_test.dart test/sync_coordinator_test.dart \
      test/polling_sync_engine_test.dart test/shared_polling_integration_test.dart
  fi
fi

printf '\n== Resultado\n'
printf '%s\n' "${RESULTS[@]}"
[[ -f $LOG/servidor-go.log ]] && grep -h '^skipped:' "$LOG/servidor-go.log" | sed 's/^/servidor-go /'
exit $FAILED
