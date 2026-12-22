import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';
import '../sync/sync_coordinator.dart';
import '../sync/syncthing_binary.dart';
import 'token_store.dart';

/// Holds the API client for the server the user is connected to, plus
/// whether they're currently authenticated — self-hosted, so this is
/// necessarily created per-session from a server URL the user types in,
/// never a fixed host. syncCoordinator is created alongside the client but
/// does nothing (no local Syncthing started) until a screen actually calls
/// ensureReady() — most sessions never touch the Sincronização screen.
class SessionState {
  const SessionState({
    this.client,
    this.username,
    this.syncCoordinator,
    this.isRestoring = false,
    this.restoringServer,
    this.restoreProblem,
  });

  final LvApiClient? client;
  final String? username;
  final SyncCoordinator? syncCoordinator;

  /// True only while restore() (called once from main() at startup) is
  /// still trying a previously saved session — LoginScreen shows a plain
  /// spinner instead of the form during this window, so a valid saved
  /// session never flashes the login form before redirecting away from it.
  final bool isRestoring;

  /// The saved session's server while restore() runs (shown on the opening
  /// screen), and afterwards when it could not be reached — then
  /// [restoreProblem] says so and the session stays saved for a retry.
  final String? restoringServer;
  final String? restoreProblem;

  bool get isLoggedIn => client != null;
}

class SessionNotifier extends StateNotifier<SessionState> {
  SessionNotifier({TokenStore? tokenStore})
    : _tokenStore = tokenStore ?? TokenStore(),
      super(const SessionState());

  final TokenStore _tokenStore;

  Future<void> _activate(LvApiClient client, String username) async {
    final appSupportDir = await getApplicationSupportDirectory();
    state = SessionState(
      client: client,
      username: username,
      syncCoordinator: SyncCoordinator(
        syncApi: SyncApi(client),
        filesApi: FilesApi(client),
        syncthingBinaryPath: resolveSyncthingBinaryPath(),
        // Scoped per server and account (see homeDirForAccount) so logging
        // into another one doesn't reuse the pairing marker of the first.
        // Keyed off client.baseUrl (the resolved http(s):// address, after
        // AuthApi.connect's scheme fallback) rather than whatever raw text
        // the user typed — restore() below only ever has the resolved form
        // saved, so this must be the same value login() hashes, or a
        // restored session would land in a different homeDir than the
        // original interactive login used and look un-paired.
        homeDir: homeDirForAccount(
          appSupportDir.path,
          client.baseUrl,
          username,
        ),
        deviceName: Platform.localHostname,
        platformName: Platform.operatingSystem,
      ),
    );
  }

  /// Wraps whatever LvApiClient.onRenewNeeded is already installed so a
  /// background token renewal (see LvApiClient._maybeRenew) also updates
  /// the persisted copy — otherwise the token saved at login time slowly
  /// goes stale while the app stays open, and a restore() long after would
  /// resume with an already-expired token instead of the fresher one this
  /// session has actually been using.
  void _persistRenewalsToo(LvApiClient client, String username) {
    final renew = client.onRenewNeeded;
    client.onRenewNeeded = () async {
      await renew?.call();
      final token = client.token;
      if (token != null) {
        await _tokenStore.save(
          serverUrl: client.baseUrl,
          username: username,
          token: token,
        );
      }
    };
  }

  /// [remember] is the "Permanecer conectado" checkbox on LoginScreen — it
  /// decides two things together, not independently: whether the session
  /// is saved to disk at all (so a later launch can resume it instead of
  /// asking for the password again, see restore()), AND whether the token
  /// itself is long-lived server-side (see AuthApi.login). A short-lived
  /// token still renews fine while the app stays open, but restore()ing one
  /// after being closed longer than its short expiry would always fail
  /// (nothing left to renew) — silently defeating "remember me" for exactly
  /// the case ("I closed the app overnight") it exists for.
  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
    required bool remember,
  }) async {
    final client = await AuthApi.connect(
      serverUrl: serverUrl,
      username: username,
      password: password,
      remember: remember,
    );

    if (remember) {
      // Done BEFORE state is marked logged in: if this throws (secure
      // storage unavailable), login should fail loudly rather than leave
      // the user looking logged in with "remember me" silently, permanently
      // broken for this run.
      try {
        await _tokenStore.save(
          serverUrl: client.baseUrl,
          username: username,
          token: client.token!,
        );
      } catch (_) {
        client.close();
        rethrow;
      }
      _persistRenewalsToo(client, username);
    }

    await _activate(client, username);
  }

  /// How long restore() waits for the server before giving up for now.
  static const restoreTimeout = Duration(seconds: 20);

  /// Tries to resume a previously saved session — called once from main()
  /// at startup (and by "Tentar de novo"), never by login() itself. A no-op
  /// (leaves the login screen showing) when nothing was saved. Only a
  /// server that REJECTS the token (401/403) forgets the session; a server
  /// that can't be reached right now (down, restarting, slow) leaves it
  /// saved and says so — it used to be erased on any error, so a server
  /// restart meant typing the password again.
  Future<void> restore() async {
    state = const SessionState(isRestoring: true);
    final saved = await _tokenStore.load();
    if (saved == null) {
      state = const SessionState();
      return;
    }
    state = SessionState(isRestoring: true, restoringServer: saved.serverUrl);

    final client = LvApiClient(baseUrl: saved.serverUrl)..token = saved.token;
    try {
      final auth = AuthApi(client);
      // Confirms the saved token still works AND rolls it over immediately
      // — cheaper and simpler than first probing whether it's still valid,
      // since renewing is exactly what a still-valid token needs anyway
      // (see LvApiClient.onRenewNeeded's own doc: a session otherwise just
      // silently 401s once the token's original expiry passes).
      final freshToken = await auth.renew().timeout(restoreTimeout);
      client.onRenewNeeded = auth.renew;
      _persistRenewalsToo(client, saved.username);
      await _tokenStore.save(
        serverUrl: saved.serverUrl,
        username: saved.username,
        token: freshToken,
      );
      await _activate(client, saved.username);
    } on LvApiException catch (e) {
      client.close();
      if (e.statusCode == 401 || e.statusCode == 403) {
        await _tokenStore.clear();
        state = const SessionState();
      } else {
        _unreachable(saved.serverUrl);
      }
    } catch (_) {
      client.close();
      _unreachable(saved.serverUrl);
    }
  }

  void _unreachable(String serverUrl) {
    state = SessionState(
      restoringServer: serverUrl,
      restoreProblem: appStrings.loginRestoreUnreachable(
        displayServer(serverUrl),
      ),
    );
  }

  Future<void> logout() async {
    await state.syncCoordinator?.dispose();
    state.client?.close();
    await _tokenStore.clear();
    state = const SessionState();
  }
}

/// A server address without the scheme, for messages: "localhost:8880".
String displayServer(String serverUrl) => serverUrl
    .replaceFirst(RegExp(r'^https?://'), '')
    .replaceFirst(RegExp(r'/$'), '');

final sessionProvider = StateNotifierProvider<SessionNotifier, SessionState>(
  (ref) => SessionNotifier(),
);
