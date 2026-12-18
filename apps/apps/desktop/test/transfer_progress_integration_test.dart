// The transfer line of a folder card ("X de Y · MB/s · tempo · faltam N
// arquivos") fed by a REAL local Syncthing and the REAL backend
// (127.0.0.1:8880): 300 MB downloaded, then 200 MB uploaded. Skipped by
// default; run:
//   LV_OD_USER=<user> LV_OD_PASSWORD_FILE=<file> \
//     flutter test test/transfer_progress_integration_test.dart --run-skipped
@Skip('needs the server at 127.0.0.1:8880 and a disposable test user')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';
import 'package:fbsync_desktop/src/sync/syncthing_binary.dart';
import 'package:fbsync_desktop/src/sync/transfer_progress.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

void main() {
  test('progress follows what is arriving and what is leaving', () async {
    final client = LvApiClient(baseUrl: testServer);
    await AuthApi(client).login(
      Platform.environment['LV_OD_USER']!,
      File(Platform.environment['LV_OD_PASSWORD_FILE']!)
          .readAsStringSync()
          .trim(),
    );
    final syncApi = SyncApi(client);
    final files = FilesApi(client);
    final home = Directory.systemTemp.createTempSync('progress_home_');
    final local = Directory('${home.path}/pasta');
    final coordinator = SyncCoordinator(
      syncApi: syncApi,
      filesApi: files,
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: '${home.path}/st',
      deviceName: 'teste-progresso',
    );
    final devicesBefore = {for (final d in await syncApi.listDevices()) d.id};
    LvSyncFolder? folder;

    // Polls like the folder card does (every second) until nothing is
    // missing; returns every line shown.
    Future<List<String>> follow(String what, String stId) async {
      final p = TransferProgress();
      final lines = <String>[];
      final started = DateTime.now();
      var sawWork = false;
      while (DateTime.now().difference(started) < const Duration(minutes: 4)) {
        final mine = await coordinator.engine.folderCompletion(stId);
        final server = await coordinator.engine.folderCompletion(
          stId,
          device: coordinator.serverDeviceId,
        );
        final need = server.needBytes > mine.needBytes
            ? server.needBytes
            : mine.needBytes;
        final items = server.needItems > mine.needItems
            ? server.needItems
            : mine.needItems;
        p.add(
          needBytes: need,
          needItems: items,
          uploading: server.needBytes > mine.needBytes,
        );
        if (need > 0) sawWork = true;
        if (p.hasData) {
          final line =
              '${((p.fraction ?? 0) * 100).round()}% · '
              '${p.describe().replaceAll('\u00a0', ' ')}';
          lines.add(line);
          // ignore: avoid_print
          print('$what: $line');
        }
        if (sawWork && need == 0) break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      expect(sawWork, isTrue, reason: '$what: nada para transferir');
      return lines;
    }

    try {
      final chunk = List<int>.filled(10 * 1024 * 1024, 7);
      for (var i = 0; i < 30; i++) {
        await files.upload('/progresso-teste/f$i.bin', chunk);
      }
      folder = await coordinator.createFolder(
        label: 'progresso-teste',
        serverPath: 'progresso-teste',
        mode: LvSyncMode.bidirectional,
        localPath: local.path,
      );
      final down = await follow('baixando', folder.stFolderId);
      expect(down.last, startsWith('100% · Recebendo 300,0 MB de 300,0 MB'));
      expect(down.any((l) => l.contains('MB/s')), isTrue);

      final big = List<int>.filled(20 * 1024 * 1024, 9);
      for (var i = 0; i < 10; i++) {
        File('${local.path}/up$i.bin').writeAsBytesSync(big);
      }
      final up = await follow('enviando', folder.stFolderId);
      // Syncthing may send the first files before the first poll; what is
      // shown never steps back and ends at 100%.
      expect(up.last, startsWith('100% · Enviando'));
      final pcts = [for (final l in up) int.parse(l.split('%').first)];
      for (var i = 1; i < pcts.length; i++) {
        expect(
          pcts[i],
          greaterThanOrEqualTo(pcts[i - 1]),
          reason: up.join('\n'),
        );
      }
    } finally {
      final f = folder;
      if (f != null) await coordinator.deleteFolder(f);
      await coordinator.dispose();
      try {
        await files.delete('/progresso-teste');
      } catch (_) {}
      for (final d in await syncApi.listDevices()) {
        if (!devicesBefore.contains(d.id)) await syncApi.revokeDevice(d.id);
      }
      home.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}
