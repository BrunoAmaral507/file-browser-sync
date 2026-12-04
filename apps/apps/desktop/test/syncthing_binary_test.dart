import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/syncthing_binary.dart';

/// The names the resolver looks for on this system — the bundled binary is
/// "syncthing.exe" on Windows, and the app's own executable carries the
/// extension too.
final _binaryName = Platform.isWindows ? 'syncthing.exe' : 'syncthing';
final _executableName = Platform.isWindows
    ? 'fbsync_desktop.exe'
    : 'fbsync_desktop';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('syncthing_binary_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test(
    'finds the binary bundled next to the executable (packaged install layout)',
    () {
      final executable = File('${tempDir.path}/$_executableName')..createSync();
      Directory('${tempDir.path}/data').createSync();
      final bundledBinary = File('${tempDir.path}/data/$_binaryName')
        ..createSync();

      final resolved = resolveSyncthingBinaryPath(
        executablePath: executable.path,
        environment: const {},
        // Pinned to the fake layout so a dist/ binary in the checkout cannot
        // make this pass through the development fallback instead.
        workingDirectory: tempDir.path,
      );

      expect(resolved, bundledBinary.absolute.path);
    },
  );

  test('FBSYNC_SYNCTHING_BINARY override takes priority even when a bundled '
      'binary also exists', () {
    final executable = File('${tempDir.path}/$_executableName')..createSync();
    Directory('${tempDir.path}/data').createSync();
    File('${tempDir.path}/data/$_binaryName').createSync();

    final overrideBinary = File('${tempDir.path}/custom-syncthing')
      ..createSync();

    final resolved = resolveSyncthingBinaryPath(
      executablePath: executable.path,
      environment: {'FBSYNC_SYNCTHING_BINARY': overrideBinary.path},
    );

    expect(resolved, overrideBinary.path);
  });

  test('throws a clear error when no binary is found anywhere', () {
    final executable = File('${tempDir.path}/$_executableName')..createSync();

    expect(
      () => resolveSyncthingBinaryPath(
        executablePath: executable.path,
        environment: const {},
        workingDirectory: tempDir.path,
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('componente de sincronização'),
        ),
      ),
    );
  });
}
