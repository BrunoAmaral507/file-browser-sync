#!/usr/bin/env bash
# Builds the Syncthing binary from the copy kept in third_party/syncthing/
# (upstream tag BASE_VERSION, never modified — a prebuilt binary is never
# downloaded, and nothing is fetched from Syncthing's own repository). See
# docs/decisoes/fork-e-sync.md for the reasoning and patches/syncthing/README.md
# for the patch set.
#
# This script is the single source of truth for applying the patches and for
# the version string: the root Dockerfile runs it too, instead of repeating the
# steps in its own RUN.
#
# The source is copied to a temporary directory, the patches in
# patches/syncthing/*.patch are applied there, and the build runs there —
# third_party/syncthing/ is never touched. Working outside our git repository
# matters: inside it, `git apply` takes the patch paths as relative to the
# repository root and silently skips every file ("Skipped patch …", exit 0),
# which once produced a binary without the fix. If a patch stops applying
# (after replacing the Syncthing copy, say), the build fails with a clear
# message.
#
# Usage:
#   scripts/build-syncthing.sh                    # this OS/arch (local dev)
#   scripts/build-syncthing.sh linux amd64
#   scripts/build-syncthing.sh windows amd64
#   scripts/build-syncthing.sh --check            # patches apply AND still work
#   scripts/build-syncthing.sh --version          # print the version, build nothing
#
# Output: dist/syncthing/<goos>-<goarch>/syncthing[.exe], plus a VERSION file
# next to it holding the version that binary was built with.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYNCTHING_DIR="$ROOT_DIR/third_party/syncthing"
DIST_DIR="$ROOT_DIR/dist/syncthing"
PATCH_DIR="$ROOT_DIR/patches/syncthing"

MODE="build"
case "${1:-}" in
    --check)   MODE="check"; shift ;;
    --version) MODE="version"; shift ;;
esac

if [ ! -f "$SYNCTHING_DIR/build.go" ]; then
    echo "error: $SYNCTHING_DIR does not look like the Syncthing source (build.go not found)." >&2
    exit 1
fi

# The upstream version in third_party/syncthing, which the patches were written
# and tested against. Replacing the Syncthing copy means reviewing the patches
# and updating this file.
BASE_VERSION="$(cat "$PATCH_DIR/BASE_VERSION" 2>/dev/null || true)"
if [ -z "$BASE_VERSION" ]; then
    echo "error: $PATCH_DIR/BASE_VERSION is missing — it names the upstream version being built." >&2
    exit 1
fi

shopt -s nullglob
PATCHES=("$PATCH_DIR"/*.patch)
shopt -u nullglob

# Dependency bumps for security fixes upstream has not shipped yet: one
# "module@version" per line, applied with go get to the temp copy after the
# patches. Part of the version hash, like the patches.
DEPS_FILE="$PATCH_DIR/DEPS"
DEPS=()
if [ -f "$DEPS_FILE" ]; then
    mapfile -t DEPS < <(grep -vE '^[[:space:]]*(#|$)' "$DEPS_FILE" | tr -d '\r')
fi

# "+fbsync<N>g<hash>" = upstream plus N local patches, and which N: the hash
# covers the patch contents, so editing a patch changes the version even though
# the count did not. Two constraints from the Syncthing source, both checked by
# scripts/build-syncthing.sh --check's callers and easy to break by accident:
#   - lib/build/build.go:52 log.Fatalf()s at startup on anything its regexp
#     rejects, and the "+" suffix it accepts is lowercase alphanumerics only —
#     no dots, no dashes;
#   - lib/build/build.go:94 sets IsBeta from a plain strings.Contains(v, "-"),
#     and a beta build turns on the deadlock detector. So: no dashes.
version_string() {
    if [ ${#PATCHES[@]} -eq 0 ] && [ ${#DEPS[@]} -eq 0 ]; then
        printf '%s\n' "$BASE_VERSION"
        return
    fi
    local hash
    hash="$( { cat "${PATCHES[@]}" /dev/null; printf '%s\n' "${DEPS[@]}"; } | sha256sum | cut -c1-7)"
    printf '%s+fbsync%dg%s\n' "$BASE_VERSION" "${#PATCHES[@]}" "$hash"
}

VERSION="$(version_string)"

if [ "$MODE" = "version" ]; then
    printf '%s\n' "$VERSION"
    exit 0
fi

GOOS="${1:-$(go env GOHOSTOS 2>/dev/null || go env GOOS)}"
GOARCH="${2:-$(go env GOHOSTARCH 2>/dev/null || go env GOARCH)}"

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
cp -a "$SYNCTHING_DIR/." "$WORK_DIR/"

for patch in "${PATCHES[@]}"; do
    if ! (cd "$WORK_DIR" && git apply --check "$patch"); then
        echo "error: patch $(basename "$patch") no longer applies to third_party/syncthing ($BASE_VERSION)." >&2
        echo "Update the patch, or drop it if the fix landed upstream." >&2
        exit 1
    fi
    (cd "$WORK_DIR" && git apply "$patch")
    echo "patch applied: $(basename "$patch")"
done

if [ ${#DEPS[@]} -gt 0 ]; then
    (cd "$WORK_DIR" && go get "${DEPS[@]}")
    echo "dependencies bumped: ${DEPS[*]}"
fi

# --check: applying is not the same as working. Every patch carries its own Go
# test in the package it touches (see patches/syncthing/README.md), so run the
# tests of exactly those packages — the list comes from the patches themselves.
if [ "$MODE" = "check" ]; then
    if [ ${#PATCHES[@]} -eq 0 ]; then
        echo "no patches to check."
        exit 0
    fi
    # Only the "diff --git a/x b/x" headers name the files the patch touches;
    # matching paths anywhere in the patch would also pick up context lines and
    # send go test after a package that does not exist.
    PACKAGES="$(grep -h '^diff --git a/' "${PATCHES[@]}" \
        | sed 's|^diff --git a/||; s| b/.*||' \
        | grep '\.go$' \
        | sed -e 's|^[^/]*$|.|' -e 's|/[^/]*$||' \
        | sed -e 's|^|./|' -e 's|^\./\.$|.|' \
        | sort -u)"
    if [ -z "$PACKAGES" ]; then
        echo "error: could not work out which packages the patches touch." >&2
        exit 1
    fi
    echo "==> go test for the patched packages: $(echo "$PACKAGES" | tr '\n' ' ')"
    # go.mod asks for a newer Go than this machine's; GOTOOLCHAIN=auto (the
    # default) fetches it, which is also how the build itself gets through.
    # shellcheck disable=SC2086 # one package per word, on purpose
    (cd "$WORK_DIR" && go test $PACKAGES)
    echo "patches OK — they apply to $BASE_VERSION and their tests pass ($VERSION)."
    exit 0
fi

OUT_DIR="$DIST_DIR/${GOOS}-${GOARCH}"
mkdir -p "$OUT_DIR"

BIN_NAME="syncthing"
if [ "$GOOS" = "windows" ]; then
    BIN_NAME="syncthing.exe"
fi

echo "Building Syncthing ${VERSION} for ${GOOS}/${GOARCH}..."
(
    cd "$WORK_DIR"
    # CGO_ENABLED=0: a static binary with no glibc dependency — required to run
    # inside the product's busybox/musl image (see Dockerfile).
    VERSION="$VERSION" CGO_ENABLED=0 go run build.go -goos="$GOOS" -goarch="$GOARCH" -no-upgrade build syncthing
)
mv "$WORK_DIR/$BIN_NAME" "$OUT_DIR/$BIN_NAME"
# What the packaging scripts compare against, so a binary left over from an
# older patch set is never shipped.
printf '%s\n' "$VERSION" > "$OUT_DIR/VERSION"

echo "Binary written to: $OUT_DIR/$BIN_NAME"
