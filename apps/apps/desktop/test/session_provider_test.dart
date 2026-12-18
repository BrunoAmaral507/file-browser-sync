// Integration test against the REAL running backend (plain HTTP, no TLS —
// see docs/roadmap.md). Skipped by default; run explicitly with:
//   flutter test test/session_provider_test.dart --run-skipped
@Skip('needs the local container at localhost:8880 and FB_TEST_PASSWORD set')
library;

import 'dart:io';

import 'support/server.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:fbsync_desktop/src/session/token_store.dart';
import 'package:path_provider_linux/path_provider_linux.dart';
import 'package:path_provider_windows/path_provider_windows.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

/// In-memory stand-in for TokenStore — the real one is backed by
/// flutter_secure_storage, a MethodChannel plugin with no implementation
/// registered in a bare `flutter test` run (only a real app run wires
/// plugins up automatically), so every call throws MissingPluginException.
/// Passing the SAME instance to two different SessionNotifiers simulates
/// "the app was closed and relaunched" without touching real disk/keyring.
class _FakeTokenStore extends TokenStore {
  StoredSession? _stored;

  @override
  Future<void> save({
    required String serverUrl,
    required String username,
    required String token,
  }) async {
    _stored = StoredSession(
      serverUrl: serverUrl,
      username: username,
      token: token,
    );
  }

  @override
  Future<StoredSession?> load() async => _stored;

  @override
  Future<void> clear() async => _stored = null;
}

class _ThrowingTokenStore extends TokenStore {
  @override
  Future<void> save({
    required String serverUrl,
    required String username,
    required String token,
  }) {
    throw Exception('secure storage unavailable (simulated)');
  }
}

void main() {
  // login() calls path_provider under the hood, which needs a Flutter
  // binding + a registered platform implementation — neither exists by
  // default in a bare `flutter test` (only a real app run wires plugins up
  // automatically).
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = Platform.isWindows
      ? PathProviderWindows()
      : PathProviderLinux();
  // TestWidgetsFlutterBinding also installs an HttpOverrides that makes
  // every HTTP request return 400 without touching the network — a
  // deliberate safety default for widget tests, but this suite is a
  // real-backend integration test (see docs/roadmap.md), so undo it.
  HttpOverrides.global = null;

  // From the environment so no credential lives in the repository; see
  // .env.example.
  final username = Platform.environment['FB_TEST_USER'] ?? 'admin';
  final password = Platform.environment['FB_TEST_PASSWORD'] ?? '';

  test(
    'login falls back from https to http when the server has no TLS',
    () async {
      final notifier = SessionNotifier(tokenStore: _FakeTokenStore());
      addTearDown(() => notifier.logout());

      // The Docker test instance only speaks plain HTTP — this is exactly
      // what a user typing just "localhost:8880" (no scheme) hits. Without
      // the https->http fallback this throws instead of logging in.
      await notifier.login(
        serverUrl: Uri.parse(testServer).authority,
        username: username,
        password: password,
        remember: true,
      );

      expect(notifier.state.isLoggedIn, isTrue);
    },
  );

  test('login surfaces a real auth error without swallowing it as a connection failure', () async {
    final notifier = SessionNotifier(tokenStore: _FakeTokenStore());
    addTearDown(() => notifier.logout());

    await expectLater(
      notifier.login(
        serverUrl: Uri.parse(testServer).authority,
        username: username,
        password: 'wrong-password',
        remember: true,
      ),
      throwsA(anything),
    );
    expect(notifier.state.isLoggedIn, isFalse);
  });

  test(
    'login persists a session that a later restore() on a new notifier resumes',
    () async {
      final store = _FakeTokenStore();
      final notifier = SessionNotifier(tokenStore: store);
      addTearDown(() => notifier.state.client?.close());

      await notifier.login(
        serverUrl: Uri.parse(testServer).authority,
        username: username,
        password: password,
        remember: true,
      );
      expect(notifier.state.isLoggedIn, isTrue);

      // Simulates the app being closed and relaunched: a brand new
      // notifier, the same persisted store, no password typed anywhere.
      final resumed = SessionNotifier(tokenStore: store);
      addTearDown(() => resumed.logout());

      await resumed.restore();

      expect(resumed.state.isLoggedIn, isTrue);
      expect(resumed.state.username, username);
      expect(resumed.state.isRestoring, isFalse);
    },
  );

  test('restore() is a no-op when nothing was ever saved', () async {
    final notifier = SessionNotifier(tokenStore: _FakeTokenStore());

    await notifier.restore();

    expect(notifier.state.isLoggedIn, isFalse);
    expect(notifier.state.isRestoring, isFalse);
  });

  test(
    'restore() clears a stale/invalid saved token instead of resuming with it',
    () async {
      final store = _FakeTokenStore();
      await store.save(
        serverUrl: testServer,
        username: username,
        token: 'garbage-token-that-was-never-issued-by-the-server',
      );
      final notifier = SessionNotifier(tokenStore: store);

      await notifier.restore();

      expect(notifier.state.isLoggedIn, isFalse);
      expect(
        await store.load(),
        isNull,
        reason:
            'a token the server rejects should not be kept around for the '
            'next restore() to fail on again',
      );
    },
  );

  // VULNERABLE regression this guards against: before "Permanecer conectado"
  // existed, login() unconditionally persisted — a user who deliberately
  // unchecked it on a shared/public computer would still find themselves
  // still logged in after the app was closed and reopened.
  test('login with remember: false does not persist, so a later restore() '
      'finds nothing', () async {
    final store = _FakeTokenStore();
    final notifier = SessionNotifier(tokenStore: store);
    addTearDown(() => notifier.state.client?.close());

    await notifier.login(
      serverUrl: Uri.parse(testServer).authority,
      username: username,
      password: password,
      remember: false,
    );
    expect(notifier.state.isLoggedIn, isTrue);

    // Simulates the app being closed and relaunched — nothing should have
    // been saved for this to resume.
    final resumed = SessionNotifier(tokenStore: store);
    await resumed.restore();

    expect(resumed.state.isLoggedIn, isFalse);
  });

  // Confirms remember: false genuinely SKIPS persistence (rather than
  // attempting it and swallowing a failure) — a throwing store must not
  // fail a login that never asked to be remembered in the first place.
  test(
    'login with remember: false succeeds even if the token store would throw',
    () async {
      final notifier = SessionNotifier(tokenStore: _ThrowingTokenStore());
      addTearDown(() => notifier.state.client?.close());

      await notifier.login(
        serverUrl: Uri.parse(testServer).authority,
        username: username,
        password: password,
        remember: false,
      );

      expect(notifier.state.isLoggedIn, isTrue);
    },
  );

  test(
    'logout clears the persisted session so a later restore() finds nothing',
    () async {
      final store = _FakeTokenStore();
      final notifier = SessionNotifier(tokenStore: store);
      await notifier.login(
        serverUrl: Uri.parse(testServer).authority,
        username: username,
        password: password,
        remember: true,
      );

      await notifier.logout();

      final resumed = SessionNotifier(tokenStore: store);
      await resumed.restore();

      expect(resumed.state.isLoggedIn, isFalse);
    },
  );

  // Regression: login() must persist the token BEFORE marking the session
  // logged in — the desktop app now offers "stay logged in" as its whole
  // point, so a persistence failure has to fail the login loudly instead of
  // leaving the user looking logged in (foreground works fine off the
  // in-memory client) with "remember me" silently, permanently broken for
  // this run — the same bug class already found and fixed once in the
  // mobile app's CredentialStore (see its session_provider_test.dart).
  test('login fails (and does not mark the session logged in) when token persistence fails', () async {
    final notifier = SessionNotifier(tokenStore: _ThrowingTokenStore());

    await expectLater(
      notifier.login(
        serverUrl: Uri.parse(testServer).authority,
        username: username,
        password: password,
        remember: true,
      ),
      throwsA(anything),
    );

    expect(
      notifier.state.isLoggedIn,
      isFalse,
      reason:
          'VULNERABLE: session looked logged in even though the token was '
          'never persisted for a later restore()',
    );
  });
}
