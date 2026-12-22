// What a pass leaves for the NEXT one: every case here lost a file only on
// the second pass, which is why the one-pass tests never saw it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/sync_marker.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:lv_api_client/lv_api_client.dart';

void main() {
  late Directory dir;
  late Map<String, (String, DateTime)> server;
  late List<String> writes;
  late int uploadStatus;
  late DateTime clock;

  /// Runs once, on the way to a request whose "METHOD path" ends in the key.
  final hooks = <String, void Function()>{};

  void put(String name, String content) =>
      server[name] = (content, clock = clock.add(const Duration(minutes: 1)));

  Future<http.Response> handle(http.Request req) async {
    final path = Uri.decodeComponent(req.url.path);
    final call = '${req.method} $path';
    for (final k in hooks.keys.where(call.endsWith).toList()) {
      hooks.remove(k)!();
    }
    if (req.method != 'GET') writes.add(call);
    final name = path.split('/').last;
    if (req.method == 'POST') {
      if (uploadStatus != 200) {
        return http.Response('', uploadStatus);
      }
      put(name, req.body);
      final (body, at) = server[name]!;
      final nanos = (at.microsecondsSinceEpoch * 1000).toRadixString(16);
      return http.Response(
        '',
        200,
        headers: {'etag': '"$nanos${body.length.toRadixString(16)}"'},
      );
    }
    if (req.method == 'DELETE') {
      server.remove(name);
      return http.Response('', 204);
    }
    if (path.startsWith('/api/raw')) {
      return http.Response(server[name]!.$1, 200);
    }
    return http.Response(
      jsonEncode({
        'path': '/p',
        'name': 'p',
        'isDir': true,
        'size': 0,
        'modified': '2026-12-01T00:00:00Z',
        'items': [
          for (final e in server.entries)
            {
              'path': '/p/${e.key}',
              'name': e.key,
              'isDir': false,
              'size': e.value.$1.length,
              'modified': e.value.$2.toIso8601String(),
            },
        ],
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  Future<SyncSummary> pass(SyncFolderState state) =>
      PollingSyncEngine(
        FilesApi(
          LvApiClient(baseUrl: 'http://x', httpClient: MockClient(handle)),
        ),
      ).syncOnce(
        serverPath: 'p',
        mode: LvSyncMode.bidirectional,
        state: state,
        folderId: 'f',
      );

  File here(String name) => File('${dir.path}/$name');

  /// Written later than whatever was there: FileStat compares by the second.
  void edit(String name, String content) => here(name)
    ..writeAsStringSync(content)
    ..setLastModifiedSync(clock = clock.add(const Duration(minutes: 1)));

  Iterable<String> copies() => dir
      .listSync()
      .map((e) => e.uri.pathSegments.last)
      .where((n) => n.contains('(conflito'));

  setUp(() {
    dir = Directory.systemTemp.createTempSync('fbsync-two-');
    server = {};
    writes = [];
    hooks.clear();
    uploadStatus = 200;
    clock = DateTime.utc(2026, 12, 1);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<SyncFolderState> synced(Map<String, String> files) async {
    files.forEach(edit);
    final state = SyncFolderState(localPath: dir.path);
    await pass(state);
    writes.clear();
    return state;
  }

  test('an uploaded file does not come back on the next pass', () async {
    final state = await synced({'a.txt': 'um'});
    final s = await pass(state);
    expect(s.downloaded + s.uploaded, 0);
  });

  for (final other in [null, 'de outro cartao']) {
    test('another folder at the same path (${other ?? 'empty'}): nothing is '
        'deleted, not even on the second pass', () async {
      final state = await synced({'a.txt': 'um', 'b.txt': 'dois'});
      dir.deleteSync(recursive: true);
      dir.createSync();
      if (other != null) edit('c.txt', other);
      for (var i = 0; i < 2; i++) {
        expect((await pass(state)).warning, isNotNull);
      }
      expect(writes, isEmpty);
      expect(server.keys, {'a.txt', 'b.txt'});
      expect(readSyncMarker(dir.path), isNull);
    });
  }

  test('a conflict: this phone\'s version goes up, the server\'s stays as the '
      'copy, and the next server change does not lose it', () async {
    final state = await synced({'a.txt': 'um'});
    edit('a.txt', 'do celular');
    put('a.txt', 'do servidor');
    expect((await pass(state)).conflicts, 1);
    expect(server['a.txt']!.$1, 'do celular');
    expect(here('a.txt').readAsStringSync(), 'do celular');
    expect(here(copies().single).readAsStringSync(), 'do servidor');
    expect((await pass(state)).conflicts, 0);
    expect(copies(), hasLength(1));
  });

  test('changed on both sides to the same content: no copy', () async {
    final state = await synced({'a.txt': 'um'});
    edit('a.txt', 'igual');
    put('a.txt', 'igual');
    expect((await pass(state)).conflicts, 0);
    expect(copies(), isEmpty);
    expect(writes, isEmpty);
  });

  test('a refused upload is only tried again: no conflict, and a conflict '
      'that cannot go up does not pile up copies', () async {
    final state = await synced({'a.txt': 'um'});
    edit('a.txt', 'do celular');
    uploadStatus = 507;
    expect((await pass(state)).failed, 1);
    uploadStatus = 200;
    final s = await pass(state);
    expect((s.uploaded, s.conflicts), (1, 0));

    edit('a.txt', 'outra vez');
    put('a.txt', 'do servidor');
    uploadStatus = 507;
    await pass(state);
    await pass(state);
    expect(copies(), isEmpty);
    expect(here('a.txt').readAsStringSync(), 'outra vez');
  });

  test('edited here while its new version was coming down: kept', () async {
    final state = await synced({'a.txt': 'um'});
    put('a.txt', 'do servidor');
    hooks['GET /api/raw/p/a.txt'] = () => edit('a.txt', 'agora mesmo');
    await pass(state);
    expect(here('a.txt').readAsStringSync(), 'agora mesmo');
    expect((await pass(state)).conflicts, 1);
    expect(server['a.txt']!.$1, 'agora mesmo');
  });

  test('edited here after the scan, deleted on the server: kept', () async {
    final state = await synced({'a.txt': 'um', 'b.txt': 'dois'});
    server.remove('b.txt');
    edit('a.txt', 'sobe primeiro');
    hooks['POST /api/resources/p/a.txt'] = () => edit('b.txt', 'agora mesmo');
    await pass(state);
    expect(here('b.txt').readAsStringSync(), 'agora mesmo');
    await pass(state);
    expect(server['b.txt']!.$1, 'agora mesmo');
  });

  test('somebody else\'s change right after our upload is still new to the '
      'next pass', () async {
    final state = await synced({'a.txt': 'um', 'b.txt': 'dois'});
    edit('a.txt', 'meu');
    edit('b.txt', 'meu');
    hooks['POST /api/resources/p/b.txt'] = () =>
        put('a.txt', 'de outra pessoa');
    await pass(state);
    await pass(state);
    expect(here('a.txt').readAsStringSync(), 'de outra pessoa');
  });

  test('a pass cut short remembers the small files already done', () async {
    final state = await synced({'a.txt': 'um', 'b.txt': 'dois'});
    edit('a.txt', 'novo');
    edit('b.txt', 'novo');
    hooks['POST /api/resources/p/b.txt'] = () =>
        throw const SocketException('caiu');
    expect((await pass(state)).offline, isTrue);
    final s = await pass(state);
    expect((s.uploaded, s.conflicts), (1, 0));
  });

  test('"%" in a name reaches that very file', () async {
    final state = await synced({'a%20b.txt': 'um'});
    expect(server.keys, {'a%20b.txt'});
    here('a%20b.txt').deleteSync();
    put('a b.txt', 'outro');
    await pass(state);
    expect(server.keys, {'a b.txt'});
  });

  test('names that differ only in case: neither is touched, on either '
      'side', () async {
    final state = SyncFolderState(localPath: dir.path);
    put('Foto.jpg', 'uma');
    put('b.txt', 'b');
    await pass(state);
    put('foto.jpg', 'outra');
    for (var i = 0; i < 2; i++) {
      final result = await pass(state);
      expect(result.failed, 2);
      expect(result.failureReason, contains('foto.jpg'));
    }
    expect(here('Foto.jpg').readAsStringSync(), 'uma');
    expect(server.keys, containsAll(['Foto.jpg', 'foto.jpg', 'b.txt']));
    expect(writes, isEmpty);

    // One of them renamed: both go on.
    server['outra.jpg'] = server.remove('foto.jpg')!;
    expect((await pass(state)).failed, 0);
    expect(here('outra.jpg').readAsStringSync(), 'outra');
    expect(here('Foto.jpg').readAsStringSync(), 'uma');
    expect(writes, isEmpty);
  });
}
