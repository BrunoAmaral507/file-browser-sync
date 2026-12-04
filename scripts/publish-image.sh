#!/usr/bin/env bash
# Builds the server image and pushes it to a registry — Docker Hub unless the
# repository name says otherwise. Run `docker login` first.
#
#   scripts/publish-image.sh <user>/file-browser-sync 0.3.6
#   scripts/publish-image.sh ghcr.io/<user>/file-browser-sync 0.3.6
#   scripts/publish-image.sh <user>/file-browser-sync 0.3.6 --multi-arch
#
# Two tags are pushed: the version and `latest`. The version is also compiled
# into the binary, so `docker run --rm --entrypoint filebrowser <image> version`
# reports the same tag that was pushed, instead of "(untracked)".
#
# --multi-arch builds linux/amd64 and linux/arm64 with buildx and pushes a
# manifest list, so the image also runs on a Raspberry Pi or an ARM VPS. It
# needs the foreign architecture registered once per boot:
#   docker run --privileged --rm tonistiigi/binfmt --install all
# Expect it to be much slower: Go and Node run emulated for the foreign one.
#
# What is being redistributed: this image compiles in filebrowser (Apache-2.0)
# and Syncthing (MPL-2.0). Their licences and the Syncthing patches ride along
# in /licenses inside the image — do not remove them from the Dockerfile.
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
image="${1:-}"
version="${2:-}"
multi_arch=0
[ "${3:-}" = "--multi-arch" ] && multi_arch=1

if [ -z "$image" ] || [ -z "$version" ]; then
  echo "usage: $0 <repository> <version> [--multi-arch]" >&2
  echo "   e.g. $0 myuser/file-browser-sync 0.3.6" >&2
  exit 2
fi
case "$version" in
  v*) echo "error: give the version without a leading 'v' (got '$version')" >&2; exit 2 ;;
esac

# Pushing is not undoable: a tag that went out can be deleted from the registry
# but not from whoever already pulled it.
echo "About to push:"
echo "  $image:$version"
echo "  $image:latest"
[ $multi_arch -eq 1 ] && echo "  platforms: linux/amd64, linux/arm64"
read -r -p "Continue? Type 'yes': " answer
[ "$answer" = "yes" ] || { echo "cancelled"; exit 1; }

cd "$root_dir"

if [ $multi_arch -eq 1 ]; then
  # A builder of its own, so this never disturbs the default one.
  docker buildx inspect fbsync-publish >/dev/null 2>&1 \
    || docker buildx create --name fbsync-publish --driver docker-container >/dev/null
  docker buildx build \
    --builder fbsync-publish \
    --platform linux/amd64,linux/arm64 \
    --build-arg "APP_VERSION=$version" \
    --tag "$image:$version" \
    --tag "$image:latest" \
    --push \
    .
else
  docker build \
    --build-arg "APP_VERSION=$version" \
    --tag "$image:$version" \
    --tag "$image:latest" \
    .
  docker push "$image:$version"
  docker push "$image:latest"
fi

echo
echo "Pushed. To run the published image instead of building locally, replace"
echo "the service's 'image:' and drop 'build:' in compose.yaml:"
echo
echo "  image: $image:$version"
echo
echo "Check what went out with:"
echo "  docker run --rm --entrypoint filebrowser $image:$version version"
