// "Só baixar o que eu abrir" end to end: REAL backend (127.0.0.1:8880), a
// REAL local Syncthing, a disposable test user. Skipped by default; run:
//   LV_OD_USER=<user> LV_OD_PASSWORD_FILE=<file> \
//     flutter test test/on_demand_integration_test.dart --run-skipped
@Skip('needs the server at 127.0.0.1:8880 and a disposable test user')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/on_demand.dart';
import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';
import 'package:fbsync_desktop/src/sync/syncthing_binary.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

Future<Duration> _until(
  String what,
  Future<bool> Function() cond, {
  Duration limit = const Duration(seconds: 90),
}) async {
  final started = DateTime.now();
  while (!await cond()) {
    if (DateTime.now().difference(started) > limit) {
      fail('esperou demais: $what');
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  final took = DateTime.now().difference(started);
  // ignore: avoid_print
  print('ok: $what (${took.inMilliseconds} ms)');
  return took;
}

void main() {
  test('placeholders, open, edit, create, delete, move, free space', () async {
    final client = LvApiClient(baseUrl: testServer);
    await AuthApi(client).login(
      Platform.environment['LV_OD_USER']!,
      File(Platform.environment['LV_OD_PASSWORD_FILE']!)
          .readAsStringSync()
          .trim(),
    );
    final syncApi = SyncApi(client);
    final files = FilesApi(client);
    final home = Directory.systemTemp.createTempSync('od_home_');
    final local = Directory('${home.path}/pasta');
    final coordinator = SyncCoordinator(
      syncApi: syncApi,
      filesApi: files,
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: '${home.path}/st',
      deviceName: 'teste-sob-demanda',
    );
    final devicesBefore = {for (final d in await syncApi.listDevices()) d.id};
    LvSyncFolder? folder;
    String server(String rel) => '/od-teste/$rel';
    bool real(String rel) => File('${local.path}/$rel').existsSync();
    bool ph(String rel) =>
        File('${local.path}/$rel$placeholderSuffix').existsSync();
    Future<bool> onServer(String rel) async {
      try {
        await files.get(server(rel));
        return true;
      } on LvApiException catch (e) {
        if (e.statusCode == 404) return false;
        rethrow;
      }
    }

    try {
      await files.createDirectory('/od-teste');
      await files.upload(server('a.txt'), 'AAA'.codeUnits);
      await files.upload(server('Docs/b.txt'), 'BBBB'.codeUnits);
      await files.upload(server('Docs/c.txt'), 'CC'.codeUnits);
      await files.upload(server('Fotos/d.jpg'), List.filled(5000, 7));

      folder = await coordinator.createFolder(
        label: 'od-teste',
        serverPath: 'od-teste',
        mode: LvSyncMode.bidirectional,
        localPath: local.path,
        onDemand: true,
      );
      final od = coordinator.onDemand!;
      final id = folder.stFolderId;

      var t = await _until(
        'marcadores',
        () async =>
            ph('a.txt') &&
            ph('Docs/b.txt') &&
            ph('Docs/c.txt') &&
            ph('Fotos/d.jpg'),
      );
      // ignore: avoid_print
      print('marcadores em ${t.inMilliseconds} ms');
      expect(
        real('a.txt') || real('Docs/b.txt') || real('Fotos/d.jpg'),
        isFalse,
      );

      // Double-click a placeholder.
      final opened = await od
          .openPlaceholder('${local.path}/Docs/b.txt$placeholderSuffix')
          .timeout(const Duration(seconds: 90));
      // ignore: avoid_print
      print('ok: abrir marcador');
      expect(opened, '${local.path}/Docs/b.txt');
      expect(File(opened!).readAsStringSync(), 'BBBB');
      await _until('marcador some', () async => !ph('Docs/b.txt'));

      // Edited here: goes up.
      File(opened).writeAsStringSync('BBBB editado');
      await _until(
        'edição no servidor',
        () async =>
            String.fromCharCodes(await files.raw(server('Docs/b.txt'))) ==
            'BBBB editado',
      );

      // Created here: goes up.
      File('${local.path}/Docs/novo.txt').writeAsStringSync('novo');
      await _until('novo no servidor', () => onServer('Docs/novo.txt'));

      // New on the server: placeholder only.
      await files.upload(server('Docs/servidor.txt'), 'S'.codeUnits);
      await _until('marcador do novo', () async => ph('Docs/servidor.txt'));
      expect(real('Docs/servidor.txt'), isFalse);

      // Placeholder deleted here: deleted there (Lixeira).
      File('${local.path}/Docs/c.txt$placeholderSuffix').deleteSync();
      await _until(
        'apagado no servidor',
        () async => !await onServer('Docs/c.txt'),
      );

      // Placeholder moved here: moved there.
      Directory('${local.path}/Arquivo').createSync();
      File('${local.path}/a.txt$placeholderSuffix')
          .renameSync('${local.path}/Arquivo/a.txt$placeholderSuffix');
      await _until('movido no servidor', () => onServer('Arquivo/a.txt'));
      expect(await onServer('a.txt'), isFalse);
      // The moved placeholder stays (no re-created one at the old place).
      await Future<void>.delayed(const Duration(seconds: 12));
      expect(ph('Arquivo/a.txt'), isTrue);
      expect(ph('a.txt'), isFalse);

      // Free space: back to a placeholder, still on the server.
      await _until(
        'b.txt no servidor como está aqui',
        () => coordinator.engine.isSafelyOnServer(
          id,
          'Docs/b.txt',
          serverDeviceId: coordinator.serverDeviceId!,
        ),
      );
      final freed = await od
          .freeSpace(id, 'Docs/b.txt')
          .timeout(const Duration(seconds: 60));
      // ignore: avoid_print
      print('ok: liberar espaço');
      expect(freed, 'BBBB editado'.length);
      expect(real('Docs/b.txt'), isFalse);
      expect(ph('Docs/b.txt'), isTrue);
      await Future<void>.delayed(const Duration(seconds: 8));
      expect(
        String.fromCharCodes(await files.raw(server('Docs/b.txt'))),
        'BBBB editado',
      );

      // Pin a folder: downloads it.
      await od.setPinned(id, 'Fotos', true);
      await _until('pasta fixada baixada', () async => real('Fotos/d.jpg'));
      await _until('marcador da fixada some', () async => !ph('Fotos/d.jpg'));

      // A burst of deleted placeholders waits for a confirmation.
      for (var i = 0; i < 12; i++) {
        await files.upload(server('Lote/f$i.txt'), 'x'.codeUnits);
      }
      await _until('marcadores do lote', () async => ph('Lote/f11.txt'));
      await Future<void>.delayed(const Duration(seconds: 2));
      Directory('${local.path}/Lote').deleteSync(recursive: true);
      await _until(
        'pedido de confirmação',
        () async => (od.stateOf(id)?.pendingDeletes.length ?? 0) == 12,
      );
      expect(await onServer('Lote/f0.txt'), isTrue);
      await od.restoreDeleted(id);
      expect(ph('Lote/f0.txt'), isTrue);
      await Future<void>.delayed(const Duration(seconds: 12));
      expect(await onServer('Lote/f0.txt'), isTrue);
      expect(od.stateOf(id)?.pendingDeletes, isEmpty);

      // Back to "Baixar tudo": everything arrives, placeholders go.
      await od.disable(id);
      await _until(
        'tudo baixado',
        () async =>
            real('Docs/b.txt') && real('Lote/f5.txt') && !ph('Docs/b.txt'),
      );
    } finally {
      final f = folder;
      if (f != null) await coordinator.deleteFolder(f);
      await coordinator.dispose();
      try {
        await files.delete('/od-teste');
      } catch (_) {}
      for (final d in await syncApi.listDevices()) {
        if (!devicesBefore.contains(d.id)) await syncApi.revokeDevice(d.id);
      }
      home.deleteSync(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
