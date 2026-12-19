// The phone syncing a folder someone shared with it, through the share
// (FilesApi.shared): REAL backend (localhost:8880), two disposable users.
// Skipped by default; run:
//   LV_OWNER_USER=… LV_OWNER_PASSWORD_FILE=… \
//   LV_GUEST_USER=… LV_GUEST_PASSWORD_FILE=… \
//     flutter test test/shared_polling_integration_test.dart --run-skipped
@Skip('precisa do servidor em localhost:8880 e de dois usuários de teste')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

Future<LvApiClient> _login(String userVar, String pwVar) async {
  final client = LvApiClient(baseUrl: testServer);
  await AuthApi(client).login(
    Platform.environment[userVar]!,
    File(Platform.environment[pwVar]!).readAsStringSync().trim(),
  );
  return client;
}

void main() {
  test('Pode editar goes both ways; Pode ver only downloads', () async {
    final owner = await _login('LV_OWNER_USER', 'LV_OWNER_PASSWORD_FILE');
    final guest = await _login('LV_GUEST_USER', 'LV_GUEST_PASSWORD_FILE');
    final ownerFiles = FilesApi(owner);
    final dir = Directory.systemTemp.createTempSync('shared_phone_');
    int? grantId;
    try {
      await ownerFiles.upload('/celular-teste/do-dono.txt', 'D'.codeUnits);
      final guestId =
          (await owner.getJson(
                '/api/directory',
                query: {'q': Platform.environment['LV_GUEST_USER']!},
              ) as List<dynamic>).first['id']
              as int;
      grantId =
          ((await owner.postJson(
                '/api/grants',
                body: {
                  'path': '/celular-teste',
                  'userId': guestId,
                  'mode': 'write',
                },
              )) as Map<String, dynamic>)['id']
              as int;

      // In the guest's own files, like any folder of theirs.
      final engine = PollingSyncEngine(FilesApi(guest));
      final state = SyncFolderState(localPath: dir.path);
      await engine.syncOnce(
        serverPath: 'celular-teste',
        mode: LvSyncMode.bidirectional,
        state: state,
      );
      expect(File('${dir.path}/do-dono.txt').readAsStringSync(), 'D');

      File('${dir.path}/do-celular.txt').writeAsStringSync('C');
      final s = await engine.syncOnce(
        serverPath: 'celular-teste',
        mode: LvSyncMode.bidirectional,
        state: state,
      );
      expect(s.uploaded, 1);
      expect(
        String.fromCharCodes(
          await ownerFiles.raw('/celular-teste/do-celular.txt'),
        ),
        'C',
      );

      // Pode ver: the phone only downloads.
      await owner.putJson('/api/grants/$grantId', body: {'mode': 'read'});
      File('${dir.path}/so-aqui.txt').writeAsStringSync('X');
      await engine.syncOnce(
        serverPath: 'celular-teste',
        mode: LvSyncMode.sendOnly,
        state: state,
      );
      await expectLater(
        ownerFiles.get('/celular-teste/so-aqui.txt'),
        throwsA(isA<LvApiException>()),
      );
      // And the server refuses an upload through a read-only share.
      await expectLater(
        FilesApi(guest).upload('/celular-teste/x.txt', [1]),
        throwsA(isA<LvApiException>()),
      );
    } finally {
      if (grantId != null) await owner.deleteJson('/api/grants/$grantId');
      try {
        await ownerFiles.delete('/celular-teste');
      } catch (_) {}
      dir.deleteSync(recursive: true);
    }
  });
}
