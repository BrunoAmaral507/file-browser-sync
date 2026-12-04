// The delete rules of PollingSyncEngine, against a fake server — no
// container needed (polling_sync_engine_test.dart is the real one).
//
// What these pin down: a one-way folder must never delete a file that was
// never synced. "Só receber do servidor" used to delete any local file the
// server did not have — including a photo taken a minute ago, with no
// Lixeira on the phone to get it back from.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fbsync_mobile/src/sync/file_stat.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:lv_api_client/lv_api_client.dart';

void main() {
  late List<String> deleted;
  late Directory dir;

  /// A server whose folder holds [remote] (name -> size).
  PollingSyncEngine engineWith(Map<String, int> remote) {
    deleted = [];
    final mock = MockClient((req) async {
      if (req.method == 'DELETE') {
        deleted.add(req.url.path);
        return http.Response('', 204);
      }
      if (req.url.path.contains('/api/resources')) {
        return http.Response(
          jsonEncode({
            'path': '/p',
            'name': 'p',
            'isDir': true,
            'size': 0,
            'modified': '2026-10-30T00:00:00Z',
            'items': [
              for (final e in remote.entries)
                {
                  'path': '/p/${e.key}',
                  'name': e.key,
                  'isDir': false,
                  'size': e.value,
                  'modified': '2026-10-30T00:00:00Z',
                },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('', 404);
    });
    return PollingSyncEngine(
      FilesApi(LvApiClient(baseUrl: 'http://x', httpClient: mock)),
    );
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fbsync-guard-');
    // The folder is already marked, so the "storage was swapped" guard
    // stays out of the way.
    File('${dir.path}/.fbsync-sync-marker').createSync();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('receive-only leaves a server file this phone never had', () async {
    final engine = engineWith({'do-servidor.txt': 10});
    final state = SyncFolderState(localPath: dir.path);

    final s = await engine.syncOnce(
      serverPath: 'p',
      mode: LvSyncMode.receiveOnly,
      state: state,
    );

    expect(deleted, isEmpty, reason: 'it was never on this phone to delete');
    expect(s.deletedRemotely, 0);
  });

  test('receive-only still removes what this phone deleted', () async {
    final engine = engineWith({'antigo.txt': 10});
    final state = SyncFolderState(localPath: dir.path)
      ..lastLocal['antigo.txt'] = FileStat(
        size: 10,
        modified: DateTime.utc(2026, 10, 29),
      );

    final s = await engine.syncOnce(
      serverPath: 'p',
      mode: LvSyncMode.receiveOnly,
      state: state,
    );

    expect(deleted.single, '/api/resources/p/antigo.txt');
    expect(s.deletedRemotely, 1);
  });

  test('send-only keeps a photo taken on the phone', () async {
    File('${dir.path}/foto.jpg').writeAsStringSync('nova');
    final engine = engineWith({});
    final state = SyncFolderState(localPath: dir.path);

    final s = await engine.syncOnce(
      serverPath: 'p',
      mode: LvSyncMode.sendOnly,
      state: state,
    );

    expect(File('${dir.path}/foto.jpg').existsSync(), isTrue);
    expect(s.deletedLocally, 0);
  });

  test('send-only still follows a deletion made on the server', () async {
    File('${dir.path}/baixado.txt').writeAsStringSync('veio do servidor');
    final engine = engineWith({});
    final state = SyncFolderState(localPath: dir.path)
      ..lastRemote['baixado.txt'] = FileStat(
        size: 16,
        modified: DateTime.utc(2026, 10, 29),
      );

    final s = await engine.syncOnce(
      serverPath: 'p',
      mode: LvSyncMode.sendOnly,
      state: state,
    );

    expect(File('${dir.path}/baixado.txt').existsSync(), isFalse);
    expect(s.deletedLocally, 1);
  });
}
