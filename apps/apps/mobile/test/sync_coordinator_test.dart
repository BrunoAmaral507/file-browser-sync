// Integration test against a REAL running backend (see docs/roadmap.md —
// the local Docker test instance at localhost:8880). Skipped by default
// since it needs that container up; run explicitly with:
//   flutter test test/sync_coordinator_test.dart --run-skipped
@Skip('needs the local container at localhost:8880 and FB_TEST_PASSWORD set')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/sync_coordinator.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

void main() {
  final baseUrl = testServer;
  // From the environment so no credential lives in the repository; see
  // .env.example.
  final username = Platform.environment['FB_TEST_USER'] ?? 'admin';
  final password = Platform.environment['FB_TEST_PASSWORD'] ?? '';

  late LvApiClient client;
  late SyncApi syncApi;

  setUp(() async {
    client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    syncApi = SyncApi(client);
  });

  tearDown(() => client.close());

  // Exercises exactly what SyncFoldersScreen._openNewFolderDialog does:
  // pick a local folder, call coordinator.createFolder(), then sync it —
  // the one path the emulator couldn't reliably stay up long enough to
  // confirm through the real UI (see docs/roadmap.md).
  test('createFolder cria no servidor, liga a pasta local e sincroniza de '
      'ponta a ponta', () async {
    final stateFile = File(
      '${Directory.systemTemp.path}/fbsync-coordinator-test-'
      '${DateTime.now().millisecondsSinceEpoch}.json',
    );
    final localDir = await Directory.systemTemp.createTemp(
      'fbsync-coordinator-local-',
    );
    final coordinator = SyncCoordinator(
      syncApi: syncApi,
      client: client,
      stateFilePath: stateFile.path,
    );

    LvSyncFolder? folder;
    try {
      await File('${localDir.path}/foto.jpg').writeAsBytes([1, 2, 3, 4]);

      folder = await coordinator.createFolder(
        label: 'Teste Mobile',
        serverPath:
            'teste-mobile-coordinator-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
        localPath: localDir.path,
      );

      expect(
        await coordinator.localPathFor(folder.id),
        localDir.path,
        reason:
            'createFolder deve ligar a pasta local automaticamente, '
            'igual ao que a tela de sincronização espera acontecer ao '
            'tocar em "Criar"',
      );

      final summary = await coordinator.syncFolder(folder);
      expect(summary, isNotNull);
      expect(summary!.uploaded, 1);

      final remotePath = folder.path.startsWith('/')
          ? folder.path
          : '/${folder.path}';
      final remote = await FilesApi(client).get(remotePath);
      expect(remote.items.map((e) => e.name), contains('foto.jpg'));

      final allResults = await coordinator.syncAll([folder]);
      expect(
        allResults[folder.id]!.uploaded,
        0,
        reason: 'nada novo pra subir na segunda passada',
      );
    } finally {
      if (folder != null) {
        await coordinator.deleteFolder(folder, deleteFiles: true);
      }
      await localDir.delete(recursive: true);
      if (stateFile.existsSync()) await stateFile.delete();
    }
  });

  // The action SyncFoldersScreen offers for a folder that is in the account
  // but not on this phone ("Sincronizar neste celular"): no folder is
  // created server-side, only the local half is recorded — and then the
  // files come down. The screen split rests on this working.
  test(
    'uma pasta que já existe no servidor é adotada e baixa os arquivos',
    () async {
      final stateFile = File(
        '${Directory.systemTemp.path}/fbsync-adopt-test-'
        '${DateTime.now().millisecondsSinceEpoch}.json',
      );
      // Two phone folders: the first makes the folder, the second stands in
      // for "another device" taking the same server folder.
      final madeOn = await Directory.systemTemp.createTemp('fbsync-adopt-a-');
      final takenOn = await Directory.systemTemp.createTemp('fbsync-adopt-b-');
      final coordinator = SyncCoordinator(
        syncApi: syncApi,
        client: client,
        stateFilePath: stateFile.path,
      );

      LvSyncFolder? folder;
      try {
        await File('${madeOn.path}/relatorio.txt').writeAsString('conteudo');
        folder = await coordinator.createFolder(
          label: 'Teste Adocao',
          serverPath: 'teste-adocao-${DateTime.now().millisecondsSinceEpoch}',
          mode: LvSyncMode.bidirectional,
          localPath: madeOn.path,
        );
        await coordinator.syncFolder(folder);

        // Pelo caminho da pasta, não pela contagem: `flutter test` roda os
        // arquivos de teste em paralelo e as outras suítes criam e apagam
        // pastas na mesma conta, então o total muda por conta própria. A
        // contagem só passava porque o servidor local respondia rápido
        // demais para a interferência aparecer.
        Future<int> mine() async => (await syncApi.listFolders())
            .where((f) => f.path == folder!.path)
            .length;
        expect(await mine(), 1);

        // "Sincronizar neste celular", in one line: that is all the screen
        // does besides asking which phone folder it is.
        await coordinator.linkLocalFolder(folder.id, takenOn.path);
        final summary = await coordinator.syncFolder(folder);

        expect(summary, isNotNull);
        expect(summary!.downloaded, 1);
        expect(
          await File('${takenOn.path}/relatorio.txt').readAsString(),
          'conteudo',
        );
        expect(
          await mine(),
          1,
          reason:
              'adotar não pode criar uma segunda pasta no servidor — é a '
              'mesma pasta, vista de outro aparelho',
        );

        // And the way back: it leaves the account untouched.
        await coordinator.unlinkLocalFolder(folder.id);
        expect(await coordinator.localPathFor(folder.id), isNull);
        expect(
          await mine(),
          1,
          reason: 'parar aqui não pode tirar a pasta da conta',
        );
        expect(
          File('${takenOn.path}/relatorio.txt').existsSync(),
          isTrue,
          reason: 'parar de sincronizar aqui não apaga o que já baixou',
        );
      } finally {
        if (folder != null) {
          await syncApi.deleteFolder(folder.id, deleteFiles: true);
        }
        await madeOn.delete(recursive: true);
        await takenOn.delete(recursive: true);
        if (stateFile.existsSync()) await stateFile.delete();
      }
    },
  );

  // Regression: deleteFolder used to forget the local link BEFORE calling
  // the server, not after — a failed server call (network drop, folder
  // already gone) left the folder still live server-side but with no way
  // for this device to find its local files again short of relinking from
  // scratch (a full re-upload/re-download instead of a resume).
  test(
    'deleteFolder keeps the local link when the server call fails',
    () async {
      final stateFile = File(
        '${Directory.systemTemp.path}/fbsync-coordinator-test-'
        '${DateTime.now().millisecondsSinceEpoch}.json',
      );
      final localDir = await Directory.systemTemp.createTemp(
        'fbsync-coordinator-local-',
      );
      final coordinator = SyncCoordinator(
        syncApi: syncApi,
        client: client,
        stateFilePath: stateFile.path,
      );

      LvSyncFolder? folder;
      try {
        folder = await coordinator.createFolder(
          label: 'Teste Mobile Delete',
          serverPath:
              'teste-mobile-delete-${DateTime.now().millisecondsSinceEpoch}',
          mode: LvSyncMode.bidirectional,
          localPath: localDir.path,
        );

        // Removes the folder server-side out from under the coordinator, so
        // the deleteFolder call below fails on its server round trip.
        await syncApi.deleteFolder(folder.id, deleteFiles: true);

        await expectLater(
          coordinator.deleteFolder(folder, deleteFiles: true),
          throwsA(anything),
        );

        expect(
          await coordinator.localPathFor(folder.id),
          localDir.path,
          reason:
              'the local link must survive a failed server call, so a '
              'retry has something to retry against instead of looking '
              'like a brand new folder',
        );
      } finally {
        await localDir.delete(recursive: true);
        if (stateFile.existsSync()) await stateFile.delete();
      }
    },
  );
}
