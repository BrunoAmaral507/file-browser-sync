// Integration test against the REAL running backend (see docs/roadmap.md —
// the local Docker test instance at localhost:8880). Skipped by default;
// run explicitly with:
//   flutter test test/session_provider_test.dart --run-skipped
@Skip('needs the local container at localhost:8880 and FB_TEST_PASSWORD set')
library;

import 'dart:io';

import 'support/server.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/session/credential_store.dart';
import 'package:fbsync_mobile/src/session/session_provider.dart';
import 'package:path_provider_linux/path_provider_linux.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _ThrowingCredentialStore extends CredentialStore {
  @override
  Future<void> save({
    required String serverUrl,
    required String username,
    required String password,
  }) {
    throw Exception('secure storage unavailable (simulated)');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // login() calls path_provider under the hood (via syncStateFilePath) —
  // needs a Flutter binding + a registered platform implementation, absent
  // by default in a bare `flutter test` (only a real app run wires
  // plugins up automatically). Without this, syncStateFilePath() itself
  // throws MissingPluginException before login() ever reaches the
  // credential-save step this test targets.
  PathProviderPlatform.instance = PathProviderLinux();
  // Undoes the safety default that makes every HTTP request 400 without
  // touching the network — this suite is a real-backend integration test.
  HttpOverrides.global = null;

  // From the environment so no credential lives in the repository; see
  // .env.example.
  final username = Platform.environment['FB_TEST_USER'] ?? 'admin';
  final password = Platform.environment['FB_TEST_PASSWORD'] ?? '';

  // Regression: login() used to mark the session logged in (in-memory
  // state, foreground works off it fine) BEFORE persisting credentials for
  // the background sync isolate — a persistence failure left the user
  // looking logged in with background sync silently, permanently broken
  // (nothing else would ever retry that save). login() must now fail
  // loudly instead, so the caller/user actually finds out.
  test('login fails (and does not mark the session logged in) when credential persistence fails', () async {
    final notifier = SessionNotifier(
      credentialStore: _ThrowingCredentialStore(),
    );
    // No addTearDown(notifier.logout()) here: login() (see the fix) already
    // closes the LvApiClient it opened before rethrowing, so there's
    // nothing left to clean up — and logout() itself calls
    // _credentialStore.clear(), which needs a real FlutterSecureStorage
    // platform channel unavailable in a plain `flutter test` run (no
    // Android device/plugin registered here).

    await expectLater(
      notifier.login(
        serverUrl: Uri.parse(testServer).authority,
        username: username,
        password: password,
      ),
      throwsA(anything),
    );

    expect(
      notifier.state.isLoggedIn,
      isFalse,
      reason:
          'VULNERABLE: session looked logged in even though credentials '
          'were never persisted for the background sync isolate',
    );
  });
}
