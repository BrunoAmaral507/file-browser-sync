#!/bin/sh

set -e

PORT=${FB_PORT:-$(cat /config/settings.json | sh /JSON.sh | grep '\["port"\]' | awk '{print $2}')}
ADDRESS=${FB_ADDRESS:-$(cat /config/settings.json | sh /JSON.sh | grep '\["address"\]' | awk '{print $2}' | sed 's/"//g')}
ADDRESS=${ADDRESS:-localhost}

wget -q --spider http://$ADDRESS:$PORT/health || exit 1

# The web answering is not the whole product: without the sync engine the
# server still serves every page, so a dead Syncthing used to leave the
# container "healthy" forever. The manager restarts it on its own and gives
# up after 30 s of silence (syncthingmgr/engine.go) — that is the state worth
# reporting. Docker's default of 3 retries rides out an ordinary restart.
pgrep syncthing >/dev/null 2>&1 || exit 1
