// The rules come from the server before each pass; without them, no pass.
import 'dart:convert';
import 'dart:io';

import 'package:fbsync_mobile/src/sync/file_stat.dart';
import 'package:fbsync_mobile/src/sync/sync_coordinator.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/folders.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  late SyncCoordinator coordinator;
  final requests = <String>[];
  var ignoresStatus = 200;
  var patterns = <String>[];
  final folder = LvSyncFolder.fromJson(folderJson('f', label: 'f'));

  setUp(() async {
    requests.clear();
    ignoresStatus = 200;
    patterns = [];
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      await req.drain<void>();
      requests.add('${req.method} ${req.uri.path}');
      final res = req.response;
      res.headers.contentType = ContentType.json;
      if (req.uri.path.endsWith('/ignores')) {
        res.statusCode = ignoresStatus;
        res.write(jsonEncode({'patterns': patterns}));
      } else if (req.uri.path == '/api/sync/folders') {
        res.write(jsonEncode(folderJson('f', label: 'f')));
      } else {
        res.write(
          jsonEncode({
            'name': 'x',
            'path': '/x',
            'size': 0,
            'isDir': true,
            'modified': '2026-12-01T00:00:00Z',
            'items': <Object>[],
          }),
        );
      }
      await res.close();
    });
    dir = await Directory.systemTemp.createTemp('fbsync-rules-');
    File('${dir.path}/local/a.txt').createSync(recursive: true);
    File('${dir.path}/local/b.tmp').createSync(recursive: true);
    final client = LvApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
    coordinator = SyncCoordinator(
      syncApi: SyncApi(client),
      client: client,
      stateFilePath: '${dir.path}/sync_state.json',
    );
    await coordinator.linkLocalFolder('f', '${dir.path}/local');
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  Iterable<String> uploads() => requests.where((r) => r.startsWith('POST'));

  test('the pass follows the rules of the server', () async {
    patterns = ['*.tmp'];
    await coordinator.syncFolder(folder);
    expect(uploads(), ['POST /api/resources/x/a.txt']);
  });

  test('rules that could not be read: nothing is sent', () async {
    ignoresStatus = 500;
    await expectLater(
      coordinator.syncFolder(folder),
      throwsA(isA<LvApiException>()),
    );
    expect(uploads(), isEmpty);
    expect((await coordinator.loadStates())['f']!.lastSyncFailed, isTrue);
  });

  test('a rule the phone cannot follow: nothing is sent, and it says '
      'which', () async {
    patterns = ['*.tmp', '#include outro'];
    await expectLater(
      coordinator.syncFolder(folder),
      throwsA(
        isA<IgnoreRulesUnsupported>().having(
          (e) => '$e',
          'text',
          contains('#include outro'),
        ),
      ),
    );
    expect(uploads(), isEmpty);
  });

  test('what was ignored is still known after the pass is saved', () async {
    File('${dir.path}/local/.fbsync-sync-marker').createSync();
    // Forgotten here, a file deleted while ignored would be read as a
    // deletion to propagate once the rule goes.
    final store = SyncStateStore('${dir.path}/sync_state.json');
    final states = await store.load();
    final stat = FileStat(size: 0, modified: DateTime.utc(2026, 12, 1));
    states['f']!.lastLocal['b.tmp'] = stat;
    states['f']!.lastRemote['b.tmp'] = stat;
    await store.save(states);
    patterns = ['*.tmp'];
    await coordinator.syncFolder(folder);
    expect((await store.load())['f']!.ignored, {'b.tmp'});
  });

  test('a new folder gets its rules before its first pass', () async {
    await coordinator.createFolder(
      label: 'f',
      serverPath: 'x',
      mode: LvSyncMode.bidirectional,
      localPath: '${dir.path}/local',
      ignorePatterns: ['*.tmp'],
    );
    expect(requests.last, 'PUT /api/sync/folders/f/ignores');
  });

  test('rules not saved: the new folder is not left behind', () async {
    await coordinator.unlinkLocalFolder('f');
    ignoresStatus = 500;
    await expectLater(
      coordinator.createFolder(
        label: 'f',
        serverPath: 'x',
        mode: LvSyncMode.bidirectional,
        localPath: '${dir.path}/local',
        ignorePatterns: ['*.tmp'],
      ),
      throwsA(isA<LvApiException>()),
    );
    expect(requests.last, 'DELETE /api/sync/folders/f');
    expect(await coordinator.loadStates(), isEmpty);
  });
}
