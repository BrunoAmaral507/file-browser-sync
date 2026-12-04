// Integration test against a REAL running backend (see docs/roadmap.md —
// the local Docker test instance at localhost:8880). Skipped by default
// since it needs that container up; run explicitly with:
//   dart test test/integration_test.dart --run-skipped
@Skip(
  'needs the local container running at localhost:8880 and FB_TEST_PASSWORD '
  'set',
)
library;

import 'dart:convert';
import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

/// Decodes a JWT's claims without verifying its signature — fine for a test
/// that only needs to inspect what the server itself just issued, not to
/// authenticate anything.
Map<String, dynamic> _decodeJwtClaims(String token) {
  final payload = token.split('.')[1];
  final normalized = base64Url.normalize(payload);
  return jsonDecode(utf8.decode(base64Url.decode(normalized)))
      as Map<String, dynamic>;
}

void main() {
  final baseUrl =
      Platform.environment['FB_TEST_SERVER'] ?? 'http://127.0.0.1:8880';
  // From the environment so no credential lives in the repository; see
  // .env.example.
  final username = Platform.environment['FB_TEST_USER'] ?? 'admin';
  final password = Platform.environment['FB_TEST_PASSWORD'] ?? '';

  test('login succeeds and returns a usable token', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    final token = await AuthApi(client).login(username, password);
    expect(token, isNotEmpty);
    expect(client.token, token);
  });

  // VULNERABLE regression this guards against: before AuthApi.login() had a
  // `remember` parameter, the server had no way to know a client wanted
  // "permanecer conectado" — every login got the same short (~2h) token
  // regardless, so a desktop/mobile session closed overnight could never
  // actually resume without asking for the password again.
  test('login with remember:true gets a long-lived (~30 day) token', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    final token = await AuthApi(client).login(
      username,
      password,
      remember: true,
    );
    final claims = _decodeJwtClaims(token);
    expect(claims['remember'], isTrue);

    final expiresAt = DateTime.fromMillisecondsSinceEpoch(
      (claims['exp'] as int) * 1000,
    );
    final ttl = expiresAt.difference(DateTime.now());
    expect(
      ttl,
      greaterThan(const Duration(days: 29)),
      reason: 'expected a ~30 day token, got one expiring in $ttl',
    );
  });

  test(
    'login without remember gets the normal short-lived (~2h) token',
    () async {
      final client = LvApiClient(baseUrl: baseUrl);
      final token = await AuthApi(client).login(username, password);
      final claims = _decodeJwtClaims(token);
      expect(claims['remember'], isNot(true));

      final expiresAt = DateTime.fromMillisecondsSinceEpoch(
        (claims['exp'] as int) * 1000,
      );
      final ttl = expiresAt.difference(DateTime.now());
      expect(
        ttl,
        lessThan(const Duration(hours: 3)),
        reason: 'expected a ~2h token, got one expiring in $ttl',
      );
    },
  );

  test('wrong password is rejected with a clear error', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    expect(
      () => AuthApi(client).login(username, 'wrong-password'),
      throwsA(
        isA<LvApiException>().having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
  });

  test('lists the root directory after login', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);

    final root = await FilesApi(client).get('/');
    expect(root.isDir, isTrue);
  });

  test('creates a sync folder and it shows up in the list', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    final sync = SyncApi(client);

    final created = await sync.createFolder(
      path: 'teste-flutter-${DateTime.now().millisecondsSinceEpoch}',
      mode: LvSyncMode.bidirectional,
      label: 'Teste Flutter',
    );

    final folders = await sync.listFolders();
    expect(folders.map((f) => f.id), contains(created.id));

    // deleteFiles: true — without it the server-side directory this test
    // just created survives every real run, leaking test folders into the
    // shared backend indefinitely.
    await sync.deleteFolder(created.id, deleteFiles: true);
  });

  test('creating a folder shows up in the caller\'s own audit log', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    final sync = SyncApi(client);

    final path = 'teste-flutter-audit-${DateTime.now().millisecondsSinceEpoch}';
    final created = await sync.createFolder(
      path: path,
      mode: LvSyncMode.bidirectional,
      label: path,
    );

    try {
      final entries = await sync.listAudit(limit: 20);
      expect(
        entries.any((e) => e.action == 'folder.create' && e.target == path),
        isTrue,
      );
    } finally {
      await sync.deleteFolder(created.id, deleteFiles: true);
    }
  });

  // VULNERABLE regression this guards against: before folderStatus()
  // existed, a client had no way to learn a folder's CURRENT state from the
  // server — only future StateChanged events over the WebSocket, which
  // Syncthing only emits on a transition — so an already-idle folder looked
  // permanently "unknown" to a client that just started watching it.
  test('folderStatus returns a real Syncthing state for a freshly created folder', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    final sync = SyncApi(client);

    final created = await sync.createFolder(
      path: 'teste-flutter-status-${DateTime.now().millisecondsSinceEpoch}',
      mode: LvSyncMode.bidirectional,
      label: 'Teste Flutter Status',
    );

    try {
      final status = await sync.folderStatus(created.id);
      final state = status.state;
      expect(status.diskMissing, isFalse);
      const knownStates = {
        'idle',
        'scanning',
        'syncing',
        'scan-waiting',
        'sync-waiting',
        'sync-preparing',
        'error',
      };
      expect(knownStates, contains(state));
    } finally {
      await sync.deleteFolder(created.id, deleteFiles: true);
    }
  });

  // VULNERABLE regression this guards against: before folderErrors()
  // existed, a client had no way to learn WHICH files in a folder were
  // failing to sync and why — only a folder-wide "error" state with no
  // detail — the ownCloud-style per-file error message this closes the gap
  // for.
  test('folderErrors returns an empty list for a freshly created folder', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    final sync = SyncApi(client);

    final created = await sync.createFolder(
      path: 'teste-flutter-errors-${DateTime.now().millisecondsSinceEpoch}',
      mode: LvSyncMode.bidirectional,
      label: 'Teste Flutter Errors',
    );

    try {
      final errors = await sync.folderErrors(created.id);
      expect(errors, isEmpty);
    } finally {
      await sync.deleteFolder(created.id, deleteFiles: true);
    }
  });

  test('sets and reads back ignore patterns for a real folder', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    final sync = SyncApi(client);

    final created = await sync.createFolder(
      path: 'teste-flutter-ignore-${DateTime.now().millisecondsSinceEpoch}',
      mode: LvSyncMode.bidirectional,
      label: 'Teste Flutter Ignore',
    );

    try {
      // A brand new folder starts with no ignore patterns.
      expect(await sync.listIgnorePatterns(created.id), isEmpty);

      await sync.setIgnorePatterns(created.id, ['*.tmp', 'node_modules']);
      expect(
        await sync.listIgnorePatterns(created.id),
        ['*.tmp', 'node_modules'],
      );
    } finally {
      await sync.deleteFolder(created.id, deleteFiles: true);
    }
  });

  // VULNERABLE regression this guards against: before folderTree() existed,
  // a client had no way to see a folder's real on-disk contents alongside
  // which of it its own ignore patterns are currently excluding — only the
  // free-text pattern list itself (listIgnorePatterns), with no way to
  // preview its actual effect.
  test(
    'folderTree marks files matching an ignore pattern, real files created '
    'via the API',
    () async {
      final client = LvApiClient(baseUrl: baseUrl);
      await AuthApi(client).login(username, password);
      final files = FilesApi(client);
      final sync = SyncApi(client);

      final folderPath =
          'teste-flutter-tree-${DateTime.now().millisecondsSinceEpoch}';
      final created = await sync.createFolder(
        path: folderPath,
        mode: LvSyncMode.bidirectional,
        label: 'Teste Flutter Tree',
      );

      try {
        await files.upload('/$folderPath/photo.jpg', [1, 2, 3]);
        await files.upload('/$folderPath/cache.tmp', [1, 2, 3]);
        await sync.setIgnorePatterns(created.id, ['*.tmp']);

        final tree = await sync.folderTree(created.id);
        final byName = {for (final e in tree.entries) e.name: e};

        expect(byName['photo.jpg']?.ignored, isFalse);
        expect(byName['cache.tmp']?.ignored, isTrue);
      } finally {
        await sync.deleteFolder(created.id, deleteFiles: true);
      }
    },
  );

  // Regression: LvApiClient._uri used to build every request's URL with
  // Uri.parse('$baseUrl$path') — a path containing "#" or "?" got
  // re-interpreted as URI syntax (fragment / query string) instead of a
  // literal character, silently corrupting the request. This round-trips a
  // file whose name has both, through the exact API calls
  // PollingSyncEngine/SyncCoordinator use for a real upload/list/delete.
  test('file names with # and ? survive a real upload/list/delete', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    final files = FilesApi(client);

    const name = 'foto#1 (dúvida?).txt';
    const path = '/$name';
    try {
      await files.upload(path, [1, 2, 3]);

      final root = await files.get('/');
      expect(root.items.map((e) => e.name), contains(name));

      final info = await files.get(path);
      expect(info.name, name);

      final bytes = await files.raw(path);
      expect(bytes, [1, 2, 3]);
    } finally {
      await files.delete(path);
    }
  });

  test('engine status reports the sidecar as running', () async {
    final client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);

    final status = await SyncApi(client).engineStatus();
    expect(status.state, 'ativo');
  });
}
