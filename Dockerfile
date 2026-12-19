# File Browser Sync — the complete server image, built from source inside
# Docker (nothing is taken prebuilt from the host or from third-party releases):
#   1. frontend  — Vue (server/frontend) with Node 24 + pnpm from the lockfile
#   2. backend   — the filebrowser Go binary, with the frontend embedded
#   3. syncthing — third_party/syncthing (fixed upstream tag) + patches/syncthing/*.patch
#   4. runtime   — busybox/musl, same as filebrowser's own image
#
# Usage (from the repository root): docker compose up -d --build
# The host only needs Docker — the Node/Go/pnpm versions are pinned here.

## 1. Frontend
FROM node:24-alpine AS frontend
WORKDIR /src/frontend
RUN corepack enable
COPY server/frontend/package.json server/frontend/pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY server/frontend/ ./
RUN pnpm run build

## 2. Backend (filebrowser with the frontend embedded)
FROM golang:1.26-alpine AS backend
WORKDIR /src
# What `filebrowser version` and the web footer report: the release this tree
# is, bumped together with the two apps' pubspec versions.
# scripts/publish-image.sh passes the tag it is pushing instead.
ARG APP_VERSION=1.0.16
COPY server/go.mod server/go.sum ./
RUN go mod download
COPY server/ ./
COPY --from=frontend /src/frontend/dist ./frontend/dist
# CGO_ENABLED=0: a static binary — the final image is busybox/musl, no glibc.
RUN CGO_ENABLED=0 go build -o /out/filebrowser -ldflags "-s -w -X github.com/brunoamaral507/file-browser-sync/server/version.Version=${APP_VERSION}" .

## 3. Syncthing (the pinned upstream tag + this project's patches)
FROM golang:1.26-alpine AS syncthing
RUN apk add --no-cache git bash
WORKDIR /build
COPY third_party/syncthing/ ./third_party/syncthing/
COPY patches/syncthing/ ./patches/syncthing/
COPY scripts/build-syncthing.sh ./scripts/
# One source of truth: the very same script the host runs applies the patches
# (failing the build if one no longer does) and decides the version string,
# <BASE_VERSION>+fbsync<N>g<hash>. It used to be repeated here as its own RUN,
# and the two drifted. VERSION is given explicitly because the git history is
# not in the Docker context.
RUN bash scripts/build-syncthing.sh \
    && mkdir -p /out \
    && mv "dist/syncthing/$(go env GOHOSTOS)-$(go env GOHOSTARCH)/syncthing" /out/syncthing

## 4. Runtime
FROM alpine:3.23 AS fetcher
RUN apk update && \
    apk --no-cache add ca-certificates mailcap tini-static tzdata

FROM busybox:1.37.0-musl

ENV UID=1000
ENV GID=1000

RUN addgroup -g $GID user && \
    adduser -D -u $UID -G user user

COPY --chown=user:user --from=backend /out/filebrowser /bin/filebrowser
COPY --chown=user:user --from=syncthing /out/syncthing /bin/syncthing
COPY --chown=user:user server/docker/common/ /
COPY --chown=user:user server/docker/alpine/ /
COPY --chown=user:user --from=fetcher /sbin/tini-static /bin/tini
COPY --from=fetcher /etc/ca-certificates.conf /etc/ca-certificates.conf
COPY --from=fetcher /etc/ca-certificates /etc/ca-certificates
COPY --from=fetcher /etc/mime.types /etc/mime.types
COPY --from=fetcher /etc/ssl /etc/ssl
# The time-zone database. Conflict copies and old versions (.stversions) are
# named after the local time, which the server takes from TZ (see compose.yaml).
# Without zoneinfo in the image, TZ=<zone> would silently fall back to UTC.
COPY --from=fetcher /usr/share/zoneinfo /usr/share/zoneinfo
# This project's licence and NOTICE, the licences of the third-party code
# compiled in, plus the Syncthing patches applied above. Required when this
# image is redistributed (Apache-2.0 section 4, MPL-2.0 section 3.2), and enough
# on their own for someone who only has the image to see where each part came
# from and what was changed.
COPY --chown=user:user NOTICE /licenses/NOTICE
COPY --chown=user:user LICENSE /licenses/LICENSE
COPY --chown=user:user server/LICENSE /licenses/filebrowser-LICENSE
COPY --chown=user:user third_party/syncthing/LICENSE /licenses/syncthing-LICENSE
COPY --chown=user:user patches/syncthing/ /licenses/syncthing-patches/

# This image's fixed layout: the server, the Syncthing sidecar it manages, and
# the folders compose mounts. Not deployer configuration — the paths are decided
# here, so a compose file only has to say which host folder lands at each one.
# (FB_<FLAG> is how any server flag can be given through the environment.)
ENV FB_SYNCTHING_BINARY=/bin/syncthing
ENV FB_SYNCTHING_HOME=/database/syncthing
ENV FB_APPS_DIR=/apps
ENV FB_BACKUP_DIR=/backups

# /apps and /backups exist even when nothing is mounted over them: the server
# runs as UID 1000 and cannot create a folder at /, and a failure there would
# silently turn backups off.
# chmod covers init.sh too: COPY keeps the host's file mode, and a checkout that
# lost the executable bit (copied from Windows, say) made tini fail with
# "exec /init.sh failed: Permission denied".
RUN mkdir -p /config /database /srv /apps /backups && \
    chown -R user:user /config /database /srv /apps /backups \
    && chmod +x /init.sh /healthcheck.sh /bin/syncthing

# start-period covers the boot: the web answers in under a second, but the
# sync engine (which the healthcheck also looks for) takes a few more, and
# a failure inside this window never counts towards "unhealthy".
HEALTHCHECK --start-period=30s --interval=5s --timeout=3s CMD /healthcheck.sh

USER user

VOLUME /srv /config /database

EXPOSE 80

ENTRYPOINT [ "tini", "--", "/init.sh" ]
