import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/file_stat.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';

void main() {
  late Directory tempDir;
  late String statePath;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('sync_state_store_test');
    statePath = '${tempDir.path}/sync_state.json';
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  test('round-trips a saved state through load', () async {
    final store = SyncStateStore(statePath);
    final states = {
      'folder-1': SyncFolderState(
        localPath: '/sdcard/Fotos',
        lastLocal: {'a.jpg': FileStat(size: 100, modified: DateTime(2026))},
      ),
    };

    await store.save(states);
    final loaded = await store.load();

    expect(loaded.keys, contains('folder-1'));
    expect(loaded['folder-1']!.localPath, '/sdcard/Fotos');
    expect(loaded['folder-1']!.lastLocal['a.jpg']!.size, 100);
  });

  test('load returns empty (not throwing) when the file is missing', () async {
    final store = SyncStateStore(statePath);
    expect(await store.load(), isEmpty);
  });

  // Regression: a background isolate killed mid-write (WorkManager is a
  // prime candidate) used to leave a truncated/malformed state file that
  // load() would throw on — failing every future sync, foreground and
  // background alike, until the file was deleted by hand.
  test(
    'load treats a corrupted state file as "no saved state", not a fatal error',
    () async {
      File(statePath).writeAsStringSync(
        '{"folder-1": {"localPath": "/sd',
      ); // truncated mid-write

      final store = SyncStateStore(statePath);
      expect(await store.load(), isEmpty);
    },
  );

  test(
    'save leaves no .tmp file behind (writes via rename, not in place)',
    () async {
      final store = SyncStateStore(statePath);
      await store.save({
        'folder-1': SyncFolderState(localPath: '/sdcard/Fotos'),
      });

      expect(File(statePath).existsSync(), isTrue);
      expect(File('$statePath.tmp').existsSync(), isFalse);
    },
  );

  test('throws away an entry left by the old photo backup', () async {
    // The app used to have a second engine that uploaded the gallery
    // through MediaStore, and marked its entry with a sentinel instead of
    // a folder path. Leaving one in would hand the folder engine a
    // directory name that cannot exist, so Arquivos would show a folder
    // that is permanently "não encontrada".
    File(statePath).writeAsStringSync(
      '{'
      '"fotos":{"localPath":"$legacyPhotoBackupLocalPath",'
      '"lastLocal":{},"lastRemote":{},"uploadedPhotoIds":["27","28"]},'
      '"docs":{"localPath":"/sdcard/Documentos",'
      '"lastLocal":{},"lastRemote":{}}'
      '}',
    );

    final states = await SyncStateStore(statePath).load();

    expect(states.keys, ['docs'], reason: 'the photo entry is dropped');
    expect(states['docs']!.localPath, '/sdcard/Documentos');
  });

  test('an unknown field from an older version is ignored, not fatal', () {
    // uploadedPhotoIds is still in the files of anyone who had the photo
    // backup: reading one must not throw.
    final state = SyncFolderState.fromJson({
      'localPath': '/sdcard/Documentos',
      'lastLocal': <String, dynamic>{},
      'lastRemote': <String, dynamic>{},
      'uploadedPhotoIds': ['27'],
    });

    expect(state.localPath, '/sdcard/Documentos');
  });
}
