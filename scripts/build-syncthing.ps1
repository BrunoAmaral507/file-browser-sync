# Builds the Syncthing binary for Windows without needing Go on the host: it
# runs the very same scripts/build-syncthing.sh (one source of truth for the
# pinned version, the patches and the <base>+fbsyncN version string) inside a
# Go container.
#
#   powershell -File scripts\build-syncthing.ps1              # windows amd64
#   powershell -File scripts\build-syncthing.ps1 linux amd64
#
# Output: dist\syncthing\<goos>-<goarch>\syncthing[.exe]
#
# The build itself runs in a temporary copy of third_party/syncthing inside the
# container, outside any git repository, so no git settings need passing in.
param(
    [string]$Goos = 'windows',
    [string]$Goarch = 'amd64'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

# Caches the Go modules between runs (the first one downloads ~100 MB).
docker run --rm `
    -v "${root}:/w" -w /w `
    -v file-browser-sync-gomod:/go/pkg/mod `
    golang:1.26 bash scripts/build-syncthing.sh $Goos $Goarch

if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
