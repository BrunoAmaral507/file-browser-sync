# Builds the Windows installer for the desktop app — the mirror image of
# scripts/package-linux.sh:
#
#   powershell -File scripts\package-windows.ps1
#
# Output: dist\File-Browser-Sync-<version>-setup.exe
#
# Requires: Flutter with Windows desktop enabled, Visual Studio Build Tools
# with the C++ workload and the **ATL** component (the keychain plugin includes
# <atlstr.h>; it is the equivalent of libsecret-1-dev on Linux), Inno Setup 6,
# and syncthing.exe already built (scripts\build-syncthing.ps1).

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$appDir = Join-Path $root 'apps\apps\desktop'
$distDir = Join-Path $root 'dist'
$syncthing = Join-Path $root 'dist\syncthing\windows-amd64\syncthing.exe'
$bundle = Join-Path $appDir 'build\windows\x64\runner\Release'
$iss = Join-Path $appDir 'windows\installer\file-browser-sync.iss'

# The version comes from the pubspec, as on Linux — and it is the same one the
# "new version" notice compares against the published installer's name.
$version = (Select-String -Path (Join-Path $appDir 'pubspec.yaml') -Pattern '^version:\s*(\S+)').Matches[0].Groups[1].Value
$version = $version.Split('+')[0]
"Version: $version"

if (-not (Test-Path $syncthing)) {
    throw "falta $syncthing — rode scripts\build-syncthing.ps1 primeiro."
}

# Existente-mas-velho e o que a checagem acima nao ve: o binario esta la, entao
# passa, e nada mais olha de quais patches ele saiu. O VERSION e escrito pelo
# build junto com o binario (uma fonte so para o formato da versao, em
# build-syncthing.sh), e so precisa estar de acordo com ele e nao ser mais
# antigo que os patches.
$stVersionFile = Join-Path $root 'dist\syncthing\windows-amd64\VERSION'
if (-not (Test-Path $stVersionFile)) {
    throw "falta $stVersionFile - rode scripts\build-syncthing.ps1 de novo (binario anterior a esta checagem)."
}
$stExpected = (Get-Content $stVersionFile -Raw).Trim()
$stActual = ((& $syncthing --version) -split ' ')[1]
if ($stActual -ne $stExpected) {
    throw "syncthing.exe diz $stActual, mas foi empacotado como $stExpected - rode scripts\build-syncthing.ps1 de novo."
}
$newestPatch = (Get-ChildItem (Join-Path $root 'patches\syncthing') -File |
    Where-Object { $_.Extension -eq '.patch' -or $_.Name -eq 'DEPS' } |
    Measure-Object LastWriteTime -Maximum).Maximum
if ($newestPatch -and (Get-Item $stVersionFile).LastWriteTime -lt $newestPatch) {
    throw "patches/syncthing mudou depois deste syncthing.exe - rode scripts\build-syncthing.ps1 de novo."
}

$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
if (-not (Test-Path $iscc)) {
    throw "Inno Setup 6 not found. Install it with: winget install JRSoftware.InnoSetup"
}

# --no-tree-shake-icons: Flutter's icon analysis has already produced a false
# negative in this project (Icons.account_circle vanished from a release build
# with no error at all). The full font costs ~1.6 MB, irrelevant here.
Push-Location $appDir
try {
    & flutter build windows --release --no-tree-shake-icons
    if ($LASTEXITCODE -ne 0) { throw "flutter build windows falhou" }
} finally {
    Pop-Location
}

if (-not (Test-Path (Join-Path $bundle 'fbsync_desktop.exe'))) {
    throw "the build did not produce $bundle\fbsync_desktop.exe"
}

# The installer copies syncthing.exe to {app}\data; it also goes into the
# bundle here so `flutter run` and the release binary work without installing.
Copy-Item $syncthing (Join-Path $bundle 'data\syncthing.exe') -Force

New-Item -ItemType Directory -Force -Path $distDir | Out-Null
$icon = Join-Path $appDir 'windows\runner\resources\app_icon.ico'
& $iscc "/DAppVersion=$version" "/DBundleDir=$bundle" "/DSyncthingExe=$syncthing" "/DIconFile=$icon" "/DOutputDir=$distDir" $iss
if ($LASTEXITCODE -ne 0) { throw "iscc falhou" }

$out = Join-Path $distDir "File-Browser-Sync-$version-setup.exe"
"Installer written to: $out ({0:N1} MB)" -f ((Get-Item $out).Length / 1MB)
