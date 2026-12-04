import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:fbsync_desktop/src/session/token_store.dart';

/// In-memory TokenStore (the real one needs the keyring plugin).
class _MemoryTokenStore extends TokenStore {
  StoredSession? stored;

  @override
  Future<void> save({
    required String serverUrl,
    required String username,
    required String token,
  }) async {
    stored = StoredSession(
      serverUrl: serverUrl,
      username: username,
      token: token,
    );
  }

  @override
  Future<StoredSession?> load() async => stored;

  @override
  Future<void> clear() async => stored = null;
}

/// A local server answering every request with [status].
Future<HttpServer> _serverAnswering(int status) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    req.response.statusCode = status;
    await req.response.close();
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The widget-test binding fakes every HTTP request; these need the real
  // (local, loopback-only) ones.
  HttpOverrides.global = null;

  Future<(SessionNotifier, _MemoryTokenStore)> restoreAgainst(
    String serverUrl,
  ) async {
    final store = _MemoryTokenStore()
      ..stored = StoredSession(
        serverUrl: serverUrl,
        username: 'u',
        token: 'saved-token',
      );
    final notifier = SessionNotifier(tokenStore: store);
    await notifier.restore();
    return (notifier, store);
  }

  test('a token the server rejects (401) is forgotten', () async {
    final server = await _serverAnswering(401);
    addTearDown(server.close);

    final (notifier, store) = await restoreAgainst(
      'http://127.0.0.1:${server.port}',
    );

    expect(store.stored, isNull);
    expect(notifier.state.isLoggedIn, isFalse);
    expect(notifier.state.isRestoring, isFalse);
    expect(notifier.state.restoreProblem, isNull);
  });

  test('a server error (500) keeps the session saved and says so', () async {
    final server = await _serverAnswering(500);
    addTearDown(server.close);
    final url = 'http://127.0.0.1:${server.port}';

    final (notifier, store) = await restoreAgainst(url);

    expect(store.stored?.token, 'saved-token');
    expect(notifier.state.isLoggedIn, isFalse);
    expect(notifier.state.isRestoring, isFalse);
    expect(notifier.state.restoringServer, url);
    expect(
      notifier.state.restoreProblem,
      'Não foi possível conectar a 127.0.0.1:${server.port}. '
      'Sua sessão continua salva.',
    );
  });

  test('a server that is down keeps the session saved', () async {
    // A port nothing listens on: connection refused.
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();

    final (notifier, store) = await restoreAgainst('http://127.0.0.1:$port');

    expect(store.stored?.token, 'saved-token');
    expect(notifier.state.restoreProblem, contains('continua salva'));
  });

  test('displayServer drops the scheme and a trailing slash', () {
    expect(displayServer('http://localhost:8880'), 'localhost:8880');
    expect(displayServer('https://nuvem.casa.com/'), 'nuvem.casa.com');
  });
}
