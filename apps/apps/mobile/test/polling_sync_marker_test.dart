// What a sync pass does to the folder's marker. The marker is the only
// trace of a sync that survives the app being uninstalled, so a pass has
// to leave it correct — and must never upload it, never overwrite one
// belonging to another folder, and never stop satisfying the
// storage-swap guard that was its original and only job.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fbsync_mobile/src/sync/file_stat.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/sync_marker.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:lv_api_client/lv_api_client.dart';

void main() {
  late List<String> requested;
  late Directory dir;

  PollingSyncEngine engineWith(
    Map<String, int> remote, {
    bool serverOk = true,
  }) {
    requested = [];
    final mock = MockClient((req) async {
      requested.add('${req.method} ${req.url.path}');
      if (!serverOk) return http.Response('', 500);
      if (req.method == 'DELETE') return http.Response('', 204);
      if (req.method == 'POST') return http.Response('', 200);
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
      FilesApi(LvApiClient(baseUrl: 'http://nuvem.local', httpClient: mock)),
      serverUrl: 'http://nuvem.local',
    );
  }

  setUp(() => dir = Directory.systemTemp.createTempSync('fbsync-pass-'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<SyncSummary> pass(
    PollingSyncEngine engine,
    SyncFolderState state, {
    String? folderId = 'f-123',
    LvSyncMode mode = LvSyncMode.bidirectional,
  }) => engine.syncOnce(
    serverPath: 'p',
    mode: mode,
    state: state,
    folderId: folderId,
  );

  test('a first pass marks the folder with its identity', () async {
    File('${dir.path}/foto.jpg').writeAsStringSync('x');
    final engine = engineWith({});

    await pass(engine, SyncFolderState(localPath: dir.path));

    final m = readSyncMarker(dir.path)!;
    expect(m.folderId, 'f-123');
    expect(m.server, 'http://nuvem.local');
    expect(m.lastSyncAt, isNotNull);
  });

  test('the marker is never uploaded', () async {
    final engine = engineWith({});
    await pass(engine, SyncFolderState(localPath: dir.path));

    expect(
      requested.where((r) => r.contains(markerName)),
      isEmpty,
      reason: 'a dotfile is skipped by the local scan — keep it that way',
    );
  });

  test('an empty marker from an older version is filled in', () async {
    File('${dir.path}/$markerName').createSync();
    File('${dir.path}/arquivo.txt').writeAsStringSync('x');
    final engine = engineWith({});

    final s = await pass(engine, SyncFolderState(localPath: dir.path));

    expect(s.warning, isNull, reason: 'upgrading must not trip any guard');
    expect(readSyncMarker(dir.path)!.folderId, 'f-123');
  });

  test('a marker belonging to another folder is left untouched', () async {
    writeSyncMarker(
      dir.path,
      folderId: 'f-OUTRA',
      server: 'http://nuvem.local',
    );
    final before = File('${dir.path}/$markerName').readAsStringSync();
    final engine = engineWith({});

    await pass(engine, SyncFolderState(localPath: dir.path));

    expect(File('${dir.path}/$markerName').readAsStringSync(), before);
  });

  test('lastSyncAt does not advance on a pass that could not run', () async {
    writeSyncMarker(
      dir.path,
      folderId: 'f-123',
      server: 'http://nuvem.local',
      lastSyncAt: DateTime.utc(2026, 1, 1),
    );
    final engine = engineWith({}, serverOk: false);

    final s = await pass(engine, SyncFolderState(localPath: dir.path));

    expect(s.warning, isNotNull, reason: 'the server could not be read');
    expect(
      readSyncMarker(dir.path)!.lastSyncAt,
      DateTime.utc(2026, 1, 1),
      reason: 'a run of failures must never make an old baseline look fresh',
    );
  });

  test('the storage-swap guard still fires with no marker at all', () async {
    // Empty folder, no marker, but we remember files being here: the SD
    // card came loose. Must warn, never propagate the mass deletion.
    final swapped = Directory('${dir.path}/vazia')..createSync();
    final engine = engineWith({'sumiu.txt': 3});
    final state = SyncFolderState(localPath: swapped.path)
      ..lastLocal['sumiu.txt'] = FileStat(
        size: 3,
        modified: DateTime.utc(2026, 10, 29),
      );

    final s = await pass(engine, state);

    expect(s.warning, isNotNull);
    expect(s.deletedRemotely, 0);
  });
}
