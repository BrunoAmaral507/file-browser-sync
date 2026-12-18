// A folder shared with someone ("Compartilhar com pessoas", "Pode editar")
// synced on THEIR computer, end to end: REAL backend (127.0.0.1:8880), a
// REAL local Syncthing for the guest, two disposable test users. Skipped by
// default; run:
//   LV_OWNER_USER=… LV_OWNER_PASSWORD_FILE=… \
//   LV_GUEST_USER=… LV_GUEST_PASSWORD_FILE=… \
//     flutter test test/shared_sync_integration_test.dart --run-skipped
@Skip('precisa do servidor em 127.0.0.1:8880 e de dois usuários de teste')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';
import 'package:fbsync_desktop/src/sync/syncthing_binary.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

Future<void> _until(String what, Future<bool> Function() cond) async {
  final started = DateTime.now();
  while (!await cond()) {
    if (DateTime.now().difference(started) > const Duration(seconds: 90)) {
      fail('esperou demais: $what');
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  // ignore: avoid_print
  print('ok: $what (${DateTime.now().difference(started).inMilliseconds} ms)');
}

Future<LvApiClient> _login(String userVar, String pwVar) async {
  final client = LvApiClient(baseUrl: testServer);
  await AuthApi(client).login(
    Platform.environment[userVar]!,
    File(Platform.environment[pwVar]!).readAsStringSync().trim(),
  );
  return client;
}

void main() {
  test('a guest syncs a shared folder both ways; revoking stops it', () async {
    final owner = await _login('LV_OWNER_USER', 'LV_OWNER_PASSWORD_FILE');
    final guest = await _login('LV_GUEST_USER', 'LV_GUEST_PASSWORD_FILE');
    final ownerFiles = FilesApi(owner);
    final guestSync = SyncApi(guest);
    final home = Directory.systemTemp.createTempSync('shared_home_');
    final local = Directory('${home.path}/pasta');
    final coordinator = SyncCoordinator(
      syncApi: guestSync,
      filesApi: FilesApi(guest),
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: '${home.path}/st',
      deviceName: 'convidado-teste',
    );
    final devicesBefore = {for (final d in await guestSync.listDevices()) d.id};
    int? grantId;
    Future<bool> onServer(String rel) async {
      try {
        await ownerFiles.get('/compartilhada-teste/$rel');
        return true;
      } on LvApiException catch (e) {
        if (e.statusCode == 404) return false;
        rethrow;
      }
    }

    try {
      await ownerFiles.upload(
        '/compartilhada-teste/do-dono.txt',
        'D'.codeUnits,
      );
      final guestId =
          (await owner.getJson(
                '/api/directory',
                query: {'q': Platform.environment['LV_GUEST_USER']!},
              ) as List<dynamic>).first['id']
              as int;
      final grant = await owner.postJson(
        '/api/grants',
        body: {
          'path': '/compartilhada-teste',
          'userId': guestId,
          'mode': 'write',
        },
      ) as Map<String, dynamic>;
      grantId = grant['id'] as int;

      // The guest sees it in their own files, like any folder of theirs,
      // and syncs it with the regular "Sincronizar pasta".
      final root = await FilesApi(guest).get('/');
      final mount = root.items.firstWhere(
        (e) => e.isShared && e.name.startsWith('compartilhada-teste'),
      );
      expect(mount.sharedCanEdit, isTrue);
      final linked = await coordinator.createFolder(
        label: mount.name,
        serverPath: mount.name,
        mode: LvSyncMode.bidirectional,
        localPath: local.path,
      );
      expect(linked.path, mount.name);
      expect(linked.isShared, isTrue);
      expect(linked.ownerName, isNotEmpty);
      final listed = await guestSync.listFolders(includeShared: true);
      expect(listed.where((f) => f.grantId == grantId), hasLength(1));

      await _until(
        'arquivo do dono chega ao convidado',
        () async => File('${local.path}/do-dono.txt').existsSync(),
      );
      File('${local.path}/do-convidado.txt').writeAsStringSync('C');
      await _until(
        'arquivo do convidado chega ao dono',
        () => onServer('do-convidado.txt'),
      );

      // Revoked: the guest's computer is taken off the folder.
      await owner.deleteJson('/api/grants/$grantId');
      grantId = null;
      await Future<void>.delayed(const Duration(seconds: 6));
      File('${local.path}/depois.txt').writeAsStringSync('não chega');
      await Future<void>.delayed(const Duration(seconds: 10));
      expect(await onServer('depois.txt'), isFalse);
      // ignore: avoid_print
      print('ok: depois de revogar, nada chega');
      expect(
        (await guestSync.listFolders(includeShared: true))
            .where((f) => f.isShared),
        isEmpty,
      );
    } finally {
      if (grantId != null) {
        try {
          await owner.deleteJson('/api/grants/$grantId');
        } catch (_) {}
      }
      await coordinator.dispose();
      // The owner's synced folder made for the test, then its files.
      for (final f in await SyncApi(owner).listFolders()) {
        if (f.path.contains('compartilhada-teste')) {
          await SyncApi(owner).deleteFolder(f.id);
        }
      }
      try {
        await ownerFiles.delete('/compartilhada-teste');
      } catch (_) {}
      for (final d in await guestSync.listDevices()) {
        if (!devicesBefore.contains(d.id)) await guestSync.revokeDevice(d.id);
      }
      home.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}
