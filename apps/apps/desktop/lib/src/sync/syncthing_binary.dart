import 'dart:io';
import '../l10n/l10n.dart';

/// Locates the Syncthing binary this app bundles, in priority order:
/// 1. `FBSYNC_SYNCTHING_BINARY` env var override — for development or an
///    unusual install layout.
/// 2. `data/syncthing(.exe)` next to the running executable — where a real
///    package ships it: the .deb and the AppImage (`scripts/package-linux.sh`,
///    `scripts/package-linux-appimage.sh`) and the Windows installer
///    (`scripts/package-windows.ps1`), which all copy the binary there.
/// 3. `dist/syncthing/<platform>-amd64/syncthing` relative to the monorepo
///    root — for `flutter run`/`flutter build` straight from a checkout,
///    without packaging (Fase 3-era dev workflow, kept working alongside
///    the real one above).
///
/// [executablePath], [environment], and [workingDirectory] default to their
/// real [Platform]/[Directory.current] equivalents — all three overridable
/// so this can be unit-tested against a fake layout without depending on the
/// test runner's own executable path, real environment variables, or actual
/// working directory.
String resolveSyncthingBinaryPath({
  String? executablePath,
  Map<String, String>? environment,
  String? workingDirectory,
}) {
  final override =
      (environment ?? Platform.environment)['FBSYNC_SYNCTHING_BINARY'];
  if (override != null && File(override).existsSync()) return override;

  final binaryName = Platform.isWindows ? 'syncthing.exe' : 'syncthing';

  final bundled = File(
    '${File(executablePath ?? Platform.resolvedExecutable).parent.path}/data/$binaryName',
  );
  if (bundled.existsSync()) return bundled.absolute.path;

  final platformDir = switch (Platform.operatingSystem) {
    'linux' => 'linux-amd64',
    'windows' => 'windows-amd64',
    _ => null,
  };
  if (platformDir != null) {
    final candidate = File(
      '${workingDirectory ?? Directory.current.path}/../../../dist/syncthing/$platformDir/$binaryName',
    );
    if (candidate.existsSync()) return candidate.absolute.path;
  }

  final buildScript = Platform.isWindows
      ? 'scripts/build-syncthing.ps1'
      : 'scripts/build-syncthing.sh';
  throw StateError(
    appStrings.syncBinaryMissing(binaryName, buildScript),
  );
}
