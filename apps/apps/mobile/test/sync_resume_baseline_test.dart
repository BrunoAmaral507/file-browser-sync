// Relinking a folder after the app was reinstalled.
//
// Without a baseline the first pass sees every file as changed on both
// sides, so two-way mode makes a conflict copy of EVERY file present on
// both sides and re-uploads the rest — which also makes the server
// archive each replaced file into .stversions, a second full copy of the
// folder against the person's quota. These tests pin the rule that avoids
// that, and the invariant that keeps it from inventing a deletion.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/storage_access.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:lv_api_client/lv_api_client.dart';

/// The last pass this phone managed before it was wiped.
final lastSync = DateTime.utc(2026, 11, 1, 12, 0, 0);

/// The two sides NEVER share an mtime for the same file, and that is the
/// whole reason the rule compares each side against [lastSync] instead of
/// against the other: an upload is stamped with the time the server wrote
/// it, a download with the time it finished here. These two stand for a
/// pair that is perfectly in sync and still looks different.
final beforeSync = DateTime.utc(2026, 10, 31, 12, 0, 0); // phone's clock
final serverBefore = DateTime.utc(2026, 10, 31, 15, 47, 3); // server's
final afterSync = DateTime.utc(2026, 11, 2, 12, 0, 0);

void main() {
  late Directory dir;
  late List<String> writes;

  /// [remote] is name -> (size, mtime).
  PollingSyncEngine engineWith(
    Map<String, (int, DateTime)> remote, {
    Future<bool> Function()? access,
    bool serverOk = true,
  }) {
    writes = [];
    final mock = MockClient((req) async {
      if (req.method != 'GET') writes.add('${req.method} ${req.url.path}');
      if (!serverOk) return http.Response('', 500);
      if (req.method == 'DELETE' || req.method == 'POST') {
        return http.Response('', 200);
      }
      if (req.url.path.contains('/api/raw')) {
        return http.Response('baixado', 200);
      }
      return http.Response(
        jsonEncode({
          'path': '/p',
          'name': 'p',
          'isDir': true,
          'size': 0,
          'modified': lastSync.toIso8601String(),
          'items': [
            for (final e in remote.entries)
              {
                'path': '/p/${e.key}',
                'name': e.key,
                'isDir': false,
                'size': e.value.$1,
                'modified': e.value.$2.toIso8601String(),
              },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    return PollingSyncEngine(
      FilesApi(LvApiClient(baseUrl: 'http://nuvem.local', httpClient: mock)),
      hasFullAccess: access,
      serverUrl: 'http://nuvem.local',
    );
  }

  void localFile(String name, String content, DateTime modified) {
    File('${dir.path}/$name')
      ..writeAsStringSync(content)
      ..setLastModifiedSync(modified);
  }

  setUp(() => dir = Directory.systemTemp.createTempSync('fbsync-resume-'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<ResumeBaseline> resume(PollingSyncEngine engine) =>
      engine.resumeBaseline(
        serverPath: 'p',
        localPath: dir.path,
        lastSyncAt: lastSync,
      );

  test(
    'a folder nothing touched resumes whole, and the pass is a no-op',
    () async {
      localFile('a.txt', '12345', beforeSync);
      localFile('b.txt', 'xy', beforeSync);
      final engine = engineWith({
        'a.txt': (5, serverBefore),
        'b.txt': (2, serverBefore),
      });

      final baseline = await resume(engine);
      expect(baseline.resumed, 2);
      expect(baseline.needsCheck, 0);

      final s = await engine.syncOnce(
        serverPath: 'p',
        mode: LvSyncMode.bidirectional,
        state: SyncFolderState(
          localPath: dir.path,
          lastLocal: baseline.local,
          lastRemote: baseline.remote,
        ),
        folderId: 'f-1',
      );

      expect(s.uploaded, 0);
      expect(s.downloaded, 0);
      expect(s.conflicts, 0, reason: 'this is the whole point');
      expect(
        dir.listSync().map((e) => e.uri.pathSegments.last),
        isNot(contains(contains('conflito'))),
      );
      expect(writes, isEmpty, reason: 'nothing written to the server either');
    },
  );

  test(
    'a different size is not vouched for, and becomes one conflict',
    () async {
      File('${dir.path}/.fbsync-sync-marker').createSync();
      localFile('a.txt', '12345', beforeSync);
      localFile('mudou.txt', 'local maior', beforeSync);
      final engine = engineWith({
        'a.txt': (5, serverBefore),
        'mudou.txt': (3, serverBefore),
      });

      final baseline = await resume(engine);
      expect(baseline.local.keys, ['a.txt']);
      expect(baseline.needsCheck, 1);

      final s = await engine.syncOnce(
        serverPath: 'p',
        mode: LvSyncMode.bidirectional,
        state: SyncFolderState(
          localPath: dir.path,
          lastLocal: baseline.local,
          lastRemote: baseline.remote,
        ),
        folderId: 'f-1',
      );

      expect(s.conflicts, 1);
      expect(
        File('${dir.path}/mudou.txt').readAsStringSync(),
        'local maior',
        reason: 'the local copy is never overwritten by a conflict',
      );
    },
  );

  test('WITHOUT resuming, a cold start conflicts every single file', () async {
    // The damage this whole mechanism exists to avoid. Kept as a test: if
    // a relink is ever routed back through the empty baseline, this says
    // out loud what it costs — and each of those re-uploads also makes the
    // server archive the replaced file into .stversions.
    localFile('a.txt', '12345', beforeSync);
    localFile('b.txt', 'xy', beforeSync);
    final engine = engineWith({
      'a.txt': (5, serverBefore),
      'b.txt': (2, serverBefore),
    });

    final s = await engine.syncOnce(
      serverPath: 'p',
      mode: LvSyncMode.bidirectional,
      state: SyncFolderState(localPath: dir.path), // empty baseline
      folderId: 'f-1',
    );

    expect(s.conflicts, 2, reason: 'both files, not just divergent ones');
  });

  test('touched on the phone since the last pass is not vouched for', () async {
    localFile('a.txt', '12345', afterSync);
    final engine = engineWith({'a.txt': (5, serverBefore)});

    expect((await resume(engine)).local, isEmpty);
  });

  test(
    'touched on the server since the last pass is not vouched for',
    () async {
      localFile('a.txt', '12345', beforeSync);
      final engine = engineWith({'a.txt': (5, afterSync)});

      expect((await resume(engine)).local, isEmpty);
    },
  );

  test('a file transferred during that last pass still counts', () async {
    // Its mtime lands a moment after lastSyncAt — the 2s slack.
    localFile('a.txt', '12345', lastSync.add(const Duration(seconds: 1)));
    final engine = engineWith({'a.txt': (5, serverBefore)});

    expect((await resume(engine)).resumed, 1);
  });

  test('the invariant: both maps always carry the same names', () async {
    localFile('iguais.txt', '12345', beforeSync);
    localFile('so-local.txt', 'x', beforeSync);
    localFile('tamanho.txt', 'abcdef', beforeSync);
    final engine = engineWith({
      'iguais.txt': (5, serverBefore),
      'so-remoto.txt': (9, serverBefore),
      'tamanho.txt': (2, serverBefore),
    });

    final b = await resume(engine);

    expect(b.local.keys.toSet(), b.remote.keys.toSet());
    expect(b.local.keys, ['iguais.txt']);
    expect(b.local.containsKey('so-local.txt'), isFalse);
    expect(b.local.containsKey('so-remoto.txt'), isFalse);
  });

  test('never invents a deletion, in any mode', () async {
    // On one side only: the dangerous shape. A seeded name missing from
    // the other side would read as "this phone deleted it".
    localFile('a.txt', '12345', beforeSync);
    localFile('so-local.txt', 'x', beforeSync);

    for (final mode in LvSyncMode.values) {
      final engine = engineWith({
        'a.txt': (5, serverBefore),
        'so-remoto.txt': (7, serverBefore),
      });
      final baseline = await resume(engine);

      await engine.syncOnce(
        serverPath: 'p',
        mode: mode,
        state: SyncFolderState(
          localPath: dir.path,
          lastLocal: baseline.local,
          lastRemote: baseline.remote,
        ),
        folderId: 'f-1',
      );

      expect(
        writes.where((w) => w.startsWith('DELETE')),
        isEmpty,
        reason: 'no deletion reached the server in $mode',
      );
      expect(
        File('${dir.path}/so-local.txt').existsSync(),
        isTrue,
        reason: 'the phone-only file survived $mode',
      );
    }
  });

  test('a server that cannot be read throws and writes nothing', () async {
    localFile('a.txt', '12345', beforeSync);
    final engine = engineWith({}, serverOk: false);

    await expectLater(resume(engine), throwsA(isA<LvApiException>()));
  });

  test('without full storage access it refuses to infer anything', () async {
    localFile('a.txt', '12345', beforeSync);
    final engine = engineWith({
      'a.txt': (5, serverBefore),
    }, access: () async => false);

    await expectLater(resume(engine), throwsA(isA<StorageAccessDenied>()));
  });
}
