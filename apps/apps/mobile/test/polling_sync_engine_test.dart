// Integration test against a REAL running backend (see docs/roadmap.md —
// the local Docker test instance at localhost:8880). Skipped by default
// since it needs that container up; run explicitly with:
//   flutter test test/polling_sync_engine_test.dart --run-skipped
@Skip('needs the local container at localhost:8880 and FB_TEST_PASSWORD set')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/file_stat.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/storage_access.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

/// Deixa [dir] sem permissao de escrita e devolve como desfazer. O `chmod`
/// nao faz nada no Windows (o NTFS ignora o bit), e sem isto o marcador era
/// gravado e a guarda nunca disparava.
Future<void> _denyWrites(Directory dir) async {
  if (Platform.isWindows) {
    final me = Platform.environment['USERNAME']!;
    await Process.run('icacls', [dir.path, '/deny', '$me:(WD,AD)']);
  } else {
    await Process.run('chmod', ['555', dir.path]);
  }
}

Future<void> _allowWrites(Directory dir) async {
  if (Platform.isWindows) {
    final me = Platform.environment['USERNAME']!;
    await Process.run('icacls', [dir.path, '/remove:d', me]);
  } else {
    await Process.run('chmod', ['755', dir.path]);
  }
}

void main() {
  final baseUrl = testServer;
  // From the environment so no credential lives in the repository; see
  // .env.example.
  final username = Platform.environment['FB_TEST_USER'] ?? 'admin';
  final password = Platform.environment['FB_TEST_PASSWORD'] ?? '';

  late LvApiClient client;
  late SyncApi syncApi;
  late FilesApi filesApi;
  late PollingSyncEngine engine;

  setUp(() async {
    client = LvApiClient(baseUrl: baseUrl);
    await AuthApi(client).login(username, password);
    syncApi = SyncApi(client);
    filesApi = FilesApi(client);
    engine = PollingSyncEngine(filesApi);
  });

  tearDown(() => client.close());

  Future<Directory> tempLocalDir() =>
      Directory.systemTemp.createTemp('fbsync-mobile-sync-test-');

  // LvSyncFolder.path never has a leading slash (see PollingSyncEngine's own
  // normalizedPath) — only the engine handles that internally, so direct
  // FilesApi calls made here for setup/assertions need it themselves.
  String withSlash(String path) => path.startsWith('/') ? path : '/$path';

  group('servidor só recebe (aparelho só envia)', () {
    test('sobe arquivos novos/alterados e propaga exclusões', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path: 'teste-mobile-sendonly-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.receiveOnly,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await File('${localDir.path}/a.txt').writeAsString('conteudo 1');
        var result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.receiveOnly,
          state: state,
        );
        expect(result.uploaded, 1);
        expect(result.warning, isNull);

        final remoteAfterUpload = await filesApi.get(withSlash(folder.path));
        expect(remoteAfterUpload.items.map((e) => e.name), contains('a.txt'));

        await File('${localDir.path}/a.txt').delete();
        result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.receiveOnly,
          state: state,
        );
        expect(result.deletedRemotely, 1);

        final remoteAfterDelete = await filesApi.get(withSlash(folder.path));
        expect(
          remoteAfterDelete.items.map((e) => e.name),
          isNot(contains('a.txt')),
        );
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });
  });

  group('servidor só envia (aparelho só recebe)', () {
    test('baixa arquivos novos/alterados e propaga exclusões', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path:
            'teste-mobile-receiveonly-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.sendOnly,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await filesApi.upload(
          '${withSlash(folder.path)}/b.txt',
          'do servidor'.codeUnits,
        );
        var result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.sendOnly,
          state: state,
        );
        expect(result.downloaded, 1);
        expect(File('${localDir.path}/b.txt').existsSync(), isTrue);

        await filesApi.delete('${withSlash(folder.path)}/b.txt');
        result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.sendOnly,
          state: state,
        );
        expect(result.deletedLocally, 1);
        expect(File('${localDir.path}/b.txt').existsSync(), isFalse);
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });
  });

  group('bidirecional', () {
    test('sincroniza os dois sentidos e cria cópia de conflito quando os '
        'dois lados mudam o mesmo arquivo', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path: 'teste-mobile-bidi-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await File('${localDir.path}/local.txt').writeAsString('local');
        var result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );
        expect(result.uploaded, 1);

        await filesApi.upload(
          '${withSlash(folder.path)}/remoto.txt',
          'remoto'.codeUnits,
        );
        result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );
        expect(result.downloaded, 1);
        expect(File('${localDir.path}/remoto.txt').existsSync(), isTrue);

        // Changes the SAME file on both sides between two passes.
        await File('${localDir.path}/local.txt').writeAsString('mudou local');
        await filesApi.upload(
          '${withSlash(folder.path)}/local.txt',
          'mudou remoto'.codeUnits,
        );
        result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );
        expect(result.conflicts, 1);
        expect(
          await File('${localDir.path}/local.txt').readAsString(),
          'mudou local',
          reason: 'a cópia local original não deve ser sobrescrita',
        );
        final conflictFiles = localDir
            .listSync()
            .whereType<File>()
            .map((f) => f.uri.pathSegments.last)
            .where((name) => name.contains('conflito'));
        expect(conflictFiles, isNotEmpty);
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });

    // O que este teste pegou: o motor gravava a data LOCAL do arquivo como
    // linha-base do servidor depois de enviá-lo. O servidor carimba a hora em
    // que ELE gravou, então a passada seguinte lia "mudou no servidor" e
    // baixava de volta tudo o que o celular acabara de enviar — tráfego
    // dobrado em todo arquivo criado aqui. Pior: editar o arquivo no celular
    // antes dessa passada deixava os dois lados "mudados" e gerava cópia de
    // conflito de um arquivo que ninguém mais tocou. Achado em 2026-11-27.
    test('o que acabou de subir não volta na passada seguinte', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path: 'teste-mobile-naovolta-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await File('${localDir.path}/meu.txt').writeAsString('feito aqui');
        var result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );
        expect(result.uploaded, 1);

        // Nada mudou em lado nenhum entre as duas passadas.
        result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );
        expect(result.downloaded, 0, reason: 'baixou de volta o que subiu');
        expect(result.uploaded, 0);
        expect(result.conflicts, 0);
        expect(
          localDir
              .listSync()
              .whereType<File>()
              .map((f) => f.uri.pathSegments.last)
              .where((n) => n.contains('conflito')),
          isEmpty,
          reason: 'conflito inventado num arquivo que só este lado tem',
        );
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });

    // O espelho do caso acima, e pior: o arquivo baixado fica com a data de
    // AGORA no celular, e o motor guardava como linha-base local a data que o
    // arquivo tinha ANTES do download. A passada seguinte lia "mudou aqui" e
    // enviava de volta um conteúdo idêntico — no servidor isso é sobrescrita,
    // que arquiva a versão anterior em .stversions e come cota. Achado em
    // 2026-11-27.
    test('o que acabou de baixar não volta na passada seguinte', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path: 'teste-mobile-naosobe-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await filesApi.upload(
          '${withSlash(folder.path)}/doservidor.txt',
          'veio de la'.codeUnits,
        );
        // A espera não é enfeite: FileStat.matches compara ao segundo, e sem
        // ela o download cai no mesmo segundo da gravação no servidor e o
        // defeito fica escondido. Numa rede de verdade — ou com arquivo
        // grande — essa diferença é a regra, não a exceção.
        await Future<void>.delayed(const Duration(seconds: 2));
        var result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );
        expect(result.downloaded, 1);

        result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );
        expect(result.uploaded, 0, reason: 'enviou de volta o que baixou');
        expect(result.downloaded, 0);
        expect(result.conflicts, 0);
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });
  });

  group('proteção contra pasta vazia', () {
    test('não propaga exclusão em massa quando um diretório diferente (sem '
        'o marcador) aparece no mesmo caminho', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path:
            'teste-mobile-empty-guard-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await File('${localDir.path}/importante.txt')
            .writeAsString('não apagar');
        await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );

        // Simulates the storage being swapped (an SD card removed and
        // another put in its place): the real directory disappears and a new,
        // empty one — without the marker the previous pass wrote — shows up
        // at the same path. A plain "the user deleted the only file" must NOT
        // trigger this (the marker would still be there).
        await localDir.delete(recursive: true);
        await localDir.create(recursive: true);
        final result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );

        expect(result.warning, isNotNull);
        expect(result.deletedRemotely, 0);
        final remote = await filesApi.get(withSlash(folder.path));
        expect(
          remote.items.map((e) => e.name),
          contains('importante.txt'),
          reason: 'o arquivo no servidor não deveria ter sido apagado',
        );
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });

    // A media folder without "Acesso a todos os arquivos": Android shows it
    // as empty (with no error) and will not let the marker be written.
    // Simulated with an empty, read-only directory. Nothing may be deleted on
    // the server — the pass stops and asks for the permission.
    test('pasta que parece vazia e não aceita o marcador não apaga nada no '
        'servidor', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path:
            'teste-mobile-unmarkable-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await File('${localDir.path}/foto.jpg').writeAsString('foto');
        await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: state,
        );

        for (final e in localDir.listSync()) {
          e.deleteSync();
        }
        await _denyWrites(localDir);
        await expectLater(
          engine.syncOnce(
            serverPath: folder.path,
            mode: LvSyncMode.bidirectional,
            state: state,
          ),
          throwsA(isA<StorageAccessDenied>()),
        );
        final remote = await filesApi.get(withSlash(folder.path));
        expect(remote.items.map((e) => e.name), contains('foto.jpg'));
      } finally {
        await _allowWrites(localDir);
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });

    test('propaga normalmente quando o usuário realmente apaga o último '
        'arquivo (o marcador continua lá)', () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path:
            'teste-mobile-real-delete-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.receiveOnly,
      );
      final state = SyncFolderState(localPath: localDir.path);

      try {
        await File('${localDir.path}/unico.txt').writeAsString('só isso');
        await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.receiveOnly,
          state: state,
        );

        await File('${localDir.path}/unico.txt').delete();
        final result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.receiveOnly,
          state: state,
        );

        expect(result.warning, isNull);
        expect(result.deletedRemotely, 1);
        final remote = await filesApi.get(withSlash(folder.path));
        expect(remote.items.map((e) => e.name), isNot(contains('unico.txt')));
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    });
  });

  group('FileStat', () {
    test('matches ignores diferenças de sub-segundo', () {
      final a = FileStat(
        size: 10,
        modified: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      final b = FileStat(
        size: 10,
        modified: DateTime.fromMillisecondsSinceEpoch(1400),
      );
      expect(a.matches(b), isTrue);
    });

    test('matches detecta tamanho diferente', () {
      final a = FileStat(
        size: 10,
        modified: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      final b = FileStat(
        size: 20,
        modified: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      expect(a.matches(b), isFalse);
    });
  });

  // Until 2026-11-27 the engine was flat: a subfolder was skipped and the
  // phone said "Subpastas não sincronizam neste celular" — seen on a real
  // phone with a real folder that had them.
  test(
    'subpastas e pastas vazias sobem, descem e são apagadas dos dois lados',
    () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path: 'teste-mobile-subpastas-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
      );
      final remote = withSlash(folder.path);
      final state = SyncFolderState(localPath: localDir.path);
      Future<SyncSummary> pass() => engine.syncOnce(
        serverPath: folder.path,
        mode: LvSyncMode.bidirectional,
        state: state,
      );

      try {
        // Two levels down on the phone, and one on the server.
        final deep = Directory('${localDir.path}/Viagem/Dia 1')
          ..createSync(recursive: true);
        await File('${deep.path}/praia.txt').writeAsString('do celular');
        await filesApi.upload(
          '$remote/Notas/lista.txt',
          'do servidor'.codeUnits,
        );

        var result = await pass();
        expect(result.failed, 0, reason: result.failureReason);
        expect(result.uploaded, 1);
        expect(result.downloaded, 1);

        final up = await filesApi.get('$remote/Viagem/Dia 1');
        expect(up.items.map((e) => e.name), contains('praia.txt'));
        expect(
          await File('${localDir.path}/Notas/lista.txt').readAsString(),
          'do servidor',
        );

        // Nothing moved: nothing travels. The baselines carry nested names.
        result = await pass();
        expect(result.uploaded, 0);
        expect(result.downloaded, 0);

        // A file deleted on the server: deleted here. Its folder stays — it
        // is still on the server (it used to be pruned here, and then read
        // as "deleted on the phone").
        await filesApi.delete('$remote/Notas/lista.txt');
        result = await pass();
        expect(result.failed, 0, reason: result.failureReason);
        expect(result.deletedLocally, 1);
        expect(Directory('${localDir.path}/Notas').existsSync(), isTrue);
        expect(
          (await filesApi.get(remote)).items.map((e) => e.name),
          contains('Notas'),
        );

        // Deleted on the phone: deleted on the server.
        await File('${deep.path}/praia.txt').delete();
        result = await pass();
        expect(result.deletedRemotely, 1);
        final after = await filesApi.get('$remote/Viagem/Dia 1');
        expect(after.items.map((e) => e.name), isNot(contains('praia.txt')));

        // Empty folders cross both ways (the report: folders of
        // folders made on the phone, no file anywhere, never reached the
        // server).
        Directory('${localDir.path}/Vazia/Dentro').createSync(recursive: true);
        await filesApi.createDirectory('$remote/DoServidor/Funda');
        result = await pass();
        expect(result.failed, 0, reason: result.failureReason);
        expect(
          (await filesApi.get('$remote/Vazia')).items.map((e) => e.name),
          contains('Dentro'),
        );
        expect(
          Directory('${localDir.path}/DoServidor/Funda').existsSync(),
          isTrue,
        );

        // Stable: a second pass changes nothing.
        result = await pass();
        expect(result.failed, 0, reason: result.failureReason);
        expect(Directory('${localDir.path}/Vazia/Dentro').existsSync(), isTrue);

        // A folder tree deleted on the server goes here; one deleted on the
        // phone goes there.
        await filesApi.delete('$remote/DoServidor');
        Directory('${localDir.path}/Vazia').deleteSync(recursive: true);
        result = await pass();
        expect(result.failed, 0, reason: result.failureReason);
        expect(Directory('${localDir.path}/DoServidor').existsSync(), isFalse);
        final top = (await filesApi.get(remote)).items.map((e) => e.name);
        expect(top, isNot(contains('Vazia')));
        expect(top, containsAll(['Viagem', 'Notas']));
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    },
  );

  // "Retomar aqui" after a reinstall, on a folder with subfolders and empty
  // folders: the resumed baseline has to vouch for nested names and for the
  // folders themselves, or the first pass makes a conflict copy of every
  // nested file (and re-creates or deletes folders).
  test(
    'retomar depois de reinstalar: subpastas e pastas vazias não mudam nada',
    () async {
      final localDir = await tempLocalDir();
      final folder = await syncApi.createFolder(
        path: 'teste-mobile-retomar-${DateTime.now().millisecondsSinceEpoch}',
        mode: LvSyncMode.bidirectional,
      );
      final remote = withSlash(folder.path);
      try {
        Directory('${localDir.path}/Viagem/Dia 1').createSync(recursive: true);
        Directory('${localDir.path}/Vazia/Dentro').createSync(recursive: true);
        await File('${localDir.path}/Viagem/Dia 1/praia.txt')
            .writeAsString('do celular');
        await filesApi.upload(
          '$remote/Notas/lista.txt',
          'do servidor'.codeUnits,
        );
        await filesApi.createDirectory('$remote/DoServidor/Funda');

        final first = SyncFolderState(localPath: localDir.path);
        var result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: first,
        );
        expect(result.failed, 0, reason: result.failureReason);

        // The app is reinstalled: sync_state.json is gone, the folder and its
        // marker are not.
        await Future<void>.delayed(const Duration(seconds: 3));
        final baseline = await engine.resumeBaseline(
          serverPath: folder.path,
          localPath: localDir.path,
          lastSyncAt: DateTime.now(),
        );
        expect(baseline.needsCheck, 0);
        expect(baseline.resumed, 2, reason: 'praia.txt and lista.txt');

        result = await engine.syncOnce(
          serverPath: folder.path,
          mode: LvSyncMode.bidirectional,
          state: SyncFolderState(
            localPath: localDir.path,
            lastLocal: baseline.local,
            lastRemote: baseline.remote,
          ),
        );
        expect(result.failed, 0, reason: result.failureReason);
        expect(result.uploaded, 0);
        expect(result.downloaded, 0);
        expect(result.conflicts, 0);
        expect(result.deletedLocally, 0);
        expect(result.deletedRemotely, 0);
        for (final d in [
          'Viagem/Dia 1',
          'Vazia/Dentro',
          'Notas',
          'DoServidor/Funda',
        ]) {
          expect(
            Directory('${localDir.path}/$d').existsSync(),
            isTrue,
            reason: d,
          );
          await filesApi.get('$remote/$d'); // throws if it went from the server
        }
        final names = localDir
            .listSync(recursive: true)
            .map((e) => e.path)
            .where((p) => p.contains('conflito'));
        expect(names, isEmpty);
      } finally {
        await localDir.delete(recursive: true);
        await syncApi.deleteFolder(folder.id, deleteFiles: true);
      }
    },
  );
}
