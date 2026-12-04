// Two triggers for the same folder (a change made on the phone and the
// server event it causes) must not run two passes at once.
import 'dart:convert';
import 'dart:io';

import 'package:fbsync_mobile/src/sync/sync_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/folders.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  late SyncCoordinator coordinator;
  late LvSyncFolder folder;
  final uploads = <String>[];

  setUp(() async {
    uploads.clear();
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((request) async {
      await request.drain<void>();
      // Slow enough for two unguarded passes to overlap.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (request.method == 'POST') uploads.add(request.uri.path);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'name': 'x',
          'path': '/x',
          'size': 0,
          'isDir': true,
          'modified': '2026-11-29T21:42:30Z',
          'items': [
            for (final _ in uploads.take(1))
              {
                'name': 'novo.txt',
                'path': '/x/novo.txt',
                'size': 0,
                'isDir': false,
                'modified': '2026-11-29T21:42:30Z',
              },
          ],
        }),
      );
      await request.response.close();
    });
    dir = await Directory.systemTemp.createTemp('fbsync-one-pass-');
    final local = await Directory('${dir.path}/local').create();
    await File('${local.path}/novo.txt').create();
    final client = LvApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
    coordinator = SyncCoordinator(
      syncApi: SyncApi(client),
      client: client,
      stateFilePath: '${dir.path}/sync_state.json',
    );
    folder = LvSyncFolder.fromJson(folderJson('f', label: 'f'));
    await coordinator.linkLocalFolder('f', local.path);
  });

  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('duas passadas pedidas juntas enviam o arquivo uma vez só', () async {
    await Future.wait([
      coordinator.syncFolder(folder),
      coordinator.syncFolder(folder),
    ]);
    expect(uploads, hasLength(1));
  });

  test('parar de sincronizar no meio de uma passada não é desfeito', () async {
    final pass = coordinator.syncFolder(folder);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await coordinator.unlinkLocalFolder('f');
    await pass;
    expect(await coordinator.localPathFor('f'), isNull);
  });
}
