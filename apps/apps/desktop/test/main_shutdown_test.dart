// Integration test against the REAL running backend + a REAL local
// Syncthing binary — see docs/roadmap.md. Skipped by default; run
// explicitly with:
//   flutter test test/main_shutdown_test.dart --run-skipped
@Skip(
  'needs the local container at localhost:8880, the Syncthing binary and '
  'FB_TEST_PASSWORD set',
)
library;

import 'dart:io';

import 'support/server.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/main.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_linux/path_provider_linux.dart';
import 'package:path_provider_windows/path_provider_windows.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = Platform.isWindows
      ? PathProviderWindows()
      : PathProviderLinux();
  HttpOverrides.global = null; // see session_provider_test.dart
  // O TokenStore real e flutter_secure_storage, um plugin de MethodChannel:
  // num `flutter test` ninguem o implementa e o login com remember: true
  // morre com MissingPluginException antes de chegar ao que este teste mede.
  FlutterSecureStorage.setMockInitialValues({});
  // Credentials come from the environment so none is stored in the
  // repository; see .env.example.
  final username = Platform.environment['FB_TEST_USER'] ?? 'admin';
  final password = Platform.environment['FB_TEST_PASSWORD'] ?? '';

  test(
    'shutdownSyncOnSignal stops the local Syncthing subprocess before exiting',
    () async {
      final serverUrl = Uri.parse(testServer).authority;
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container
          .read(sessionProvider.notifier)
          .login(
            serverUrl: serverUrl,
            username: username,
            password: password,
            remember: true,
          );

      final client = container.read(sessionProvider).client!;
      final syncApi = SyncApi(client);
      final devicesBefore = (await syncApi.listDevices())
          .map((d) => d.id)
          .toSet();
      // login() goes through the real SessionNotifier flow (not a temp
      // homeDir like sync_coordinator_test.dart), so it pairs against the
      // real application-support dir — clean both up, or repeated runs
      // leak a device on the shared backend and skip re-pairing locally.
      // Same per-server suffix session_provider.dart derives homeDir with.
      final appSupportDir = await getApplicationSupportDirectory();
      final syncHomeDir = Directory(
        '${appSupportDir.path}/syncthing-${homeDirSuffixForServer(serverUrl)}',
      );

      try {
        final coordinator = container.read(sessionProvider).syncCoordinator!;
        await coordinator.ensureReady();
        // Captured before shutdown: dispose() nulls out
        // SyncCoordinator._engine, so coordinator.engine itself is unusable
        // for a post-shutdown check — that null-out is the intended
        // "well and truly stopped" signal, not something to work around.
        final engine = coordinator.engine;
        expect(engine.isRunning, isTrue);

        int? exitCodeSeen;
        await shutdownSyncOnSignal(container, (code) => exitCodeSeen = code);

        expect(exitCodeSeen, 0);
        expect(
          engine.isRunning,
          isFalse,
          reason:
              'the local Syncthing subprocess must be stopped, not leaked, '
              'when the app is asked to terminate',
        );
        expect(
          () => coordinator.engine,
          throwsStateError,
          reason: 'dispose() must clear the coordinator engine reference too',
        );
      } finally {
        final devicesAfter = await syncApi.listDevices();
        for (final d in devicesAfter) {
          if (!devicesBefore.contains(d.id)) await syncApi.revokeDevice(d.id);
        }
        if (syncHomeDir.existsSync()) syncHomeDir.deleteSync(recursive: true);
      }
    },
  );
}
