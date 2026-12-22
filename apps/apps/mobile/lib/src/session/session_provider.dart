import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../sync/background_sync.dart';

import '../l10n/l10n.dart';
import '../sync/sync_failure_notice.dart';
import '../sync/sync_coordinator.dart';
import '../sync/sync_paths.dart';
import '../sync/transfer_service.dart';
import 'credential_store.dart';

/// Holds the API client for the server the user is connected to, plus
/// whether they're currently authenticated — self-hosted, so this is
/// necessarily created per-session from a server URL the user types in,
/// never a fixed host.
///
/// Unlike the desktop app's SyncCoordinator (which also manages a local
/// Syncthing engine), mobile's never runs a local Syncthing — unworkable in
/// Android background limits — so it's a much lighter object: just the
/// polling engine plus this device's own folder-mapping state (see
/// docs/roadmap.md, Fase 4).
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

  /// Reopening the saved session at app start (see [SessionNotifier.restore]).
  final bool isRestoring;

  /// The saved server, while reopening or after it failed.
  final String? restoringServer;

  /// Why the saved session could not be reopened (server unreachable) —
  /// the session stays saved; the login screen offers to try again.
  final String? restoreProblem;

  bool get isLoggedIn => client != null;
}

class SessionNotifier extends StateNotifier<SessionState> {
  SessionNotifier({CredentialStore? credentialStore})
    : _credentialStore = credentialStore ?? CredentialStore(),
      super(const SessionState());

  final CredentialStore _credentialStore;
  TransferService? _transferService;
  AppLifecycleListener? _inFront;

  /// How long reopening waits for the server before saying so.
  static const restoreTimeout = Duration(seconds: 20);

  /// Reopens the saved session at app start, so the app does not ask for
  /// the server and password every time it is opened (the background
  /// sync already logs in with the same saved credentials). Only a refusal
  /// by the server (401/403: password changed, user removed) forgets them;
  /// a network error keeps them and says so — same rule as the desktop.
  Future<void> restore() async {
    state = const SessionState(isRestoring: true);
    StoredCredentials? saved;
    try {
      saved = await _credentialStore.load();
    } catch (_) {
      // Unreadable storage: the login form, as with nothing saved.
    }
    if (saved == null) {
      state = const SessionState();
      return;
    }
    state = SessionState(isRestoring: true, restoringServer: saved.serverUrl);
    try {
      final client = await AuthApi.connect(
        serverUrl: saved.serverUrl,
        username: saved.username,
        password: saved.password,
        remember: true,
      ).timeout(restoreTimeout);
      // Saved as typed ("nuvem.casa") by an older version: the background
      // pass has no login screen to work the "https://" out.
      if (client.baseUrl != saved.serverUrl) {
        await _credentialStore.save(
          serverUrl: client.baseUrl,
          username: saved.username,
          password: saved.password,
        );
      }
      await _activate(client, saved.username);
    } on LvApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        await cancelPeriodicSync();
        await _credentialStore.clear();
        state = const SessionState();
      } else {
        _unreachable(saved.serverUrl);
      }
    } catch (_) {
      _unreachable(saved.serverUrl);
    }
  }

  void _unreachable(String serverUrl) {
    state = SessionState(
      restoringServer: serverUrl,
      restoreProblem: appStrings.sessionReopenFailed(displayServer(serverUrl)),
    );
  }

  /// "Entrar com outra conta" from the reopen failure: forgets the saved
  /// session without waiting for the unreachable server.
  Future<void> forgetSavedSession() => logout();

  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    final client = await AuthApi.connect(
      serverUrl: serverUrl,
      username: username,
      password: password,
      // The app stays open for days; the short token lasts 2 h.
      remember: true,
    );

    // Saved so the background sync isolate (background_sync.dart) can log
    // in on its own when WorkManager wakes it up — it has none of this
    // in-memory state. See CredentialStore for the security tradeoff.
    //
    // Done BEFORE state is marked logged in: if this throws (secure
    // storage unavailable), login should fail loudly rather than leave the
    // user looking logged in (foreground works fine off the in-memory
    // client) with background sync silently, permanently broken — nothing
    // else would ever prompt a retry of this save.
    try {
      await _credentialStore.save(
        serverUrl: client.baseUrl,
        username: username,
        password: password,
      );
    } catch (_) {
      client.close();
      rethrow;
    }

    await _activate(client, username);
  }

  Future<void> _activate(LvApiClient client, String username) async {
    final coordinator = SyncCoordinator(
      syncApi: SyncApi(client),
      client: client,
      stateFilePath: await syncStateFilePath(),
    );
    // While the app is open, a change on the server lands here in seconds
    // instead of at the next periodic pass. Started with the session (not
    // from a screen) so it keeps working wherever the person navigates.
    coordinator.startLiveSync();
    _transferService?.stop();
    _transferService = TransferService(coordinator.activity);
    // Only in front: from behind, Android refuses the foreground service.
    void takeOver() {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(coordinator.takeOverFromBackground());
      }
    }

    // Opening the app (or coming back after a while) runs a pass: an upload
    // stopped by closing the app used to wait up to 15 min (2026-12-02).
    DateTime? openPassAt;
    void opened() {
      final now = DateTime.now();
      if (openPassAt != null &&
          now.difference(openPassAt!) < const Duration(minutes: 5)) {
        return takeOver();
      }
      openPassAt = now;
      unawaited(coordinator.takeOverFromBackground(evenIfIdle: true));
    }

    coordinator.activity.addListener(takeOver);
    _inFront?.dispose();
    _inFront = AppLifecycleListener(onResume: opened);
    opened();
    state = SessionState(
      client: client,
      username: username,
      syncCoordinator: coordinator,
    );
    await schedulePeriodicSync();
    // Asked here because this is the moment work starts happening without
    // the app open — and the only way the user ever hears that it stopped.
    await SyncFailureNotice.requestPermission();
  }

  Future<void> logout() async {
    await state.syncCoordinator?.stopLiveSync();
    _transferService?.stop();
    _transferService = null;
    _inFront?.dispose();
    _inFront = null;
    await cancelPeriodicSync();
    await _credentialStore.clear();
    state.client?.close();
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
