// The marker is the only thing about a sync that survives the app being
// uninstalled, so these pin down two things at once: that it can identify
// the folder, and that every marker written before it carried anything
// still counts as a marker — otherwise the first pass after an update
// would look like the storage was swapped.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/sync_marker.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fbsync-marker-'));
  tearDown(() => dir.deleteSync(recursive: true));

  File current() => File('${dir.path}/$markerName');
  File legacy() => File('${dir.path}/$legacyMarkerName');

  test('writes and reads back what identifies the folder', () {
    final at = DateTime.utc(2026, 11, 4, 9, 12, 40);
    expect(
      writeSyncMarker(
        dir.path,
        folderId: 'f-123',
        server: 'http://nuvem.local:8880',
        lastSyncAt: at,
      ),
      isTrue,
    );

    final m = readSyncMarker(dir.path)!;
    expect(m.existed, isTrue);
    expect(m.folderId, 'f-123');
    expect(m.server, 'http://nuvem.local:8880');
    expect(m.lastSyncAt, at);
    expect(m.markedAt, isNotNull);
    expect(m.identifies('f-123', 'http://nuvem.local:8880'), isTrue);
    expect(
      m.identifies('f-123', 'http://outro:8880'),
      isFalse,
      reason: 'ids are only unique per server',
    );
  });

  test('a folder with no marker reads as null', () {
    expect(readSyncMarker(dir.path), isNull);
    expect(readSyncMarker('${dir.path}/nao-existe'), isNull);
  });

  test('an EMPTY marker counts as marked but unidentified', () {
    current().createSync();

    final m = readSyncMarker(dir.path)!;
    expect(
      m.existed,
      isTrue,
      reason: 'the storage-swap guard must still see it',
    );
    expect(m.folderId, isNull);
    expect(m.identifies('f-123', null), isFalse, reason: 'never a false match');
    expect(markerNeedsUpgrade(m, 'f-123'), isTrue);
  });

  test('the legacy name counts, and writing always creates the new one', () {
    legacy().createSync();
    expect(readSyncMarker(dir.path)!.existed, isTrue);

    writeSyncMarker(dir.path, folderId: 'f-123');

    expect(current().existsSync(), isTrue);
    expect(legacy().existsSync(), isTrue, reason: 'the old file is left alone');
    expect(readSyncMarker(dir.path)!.folderId, 'f-123');
  });

  test('refuses to overwrite a marker naming a different folder', () {
    writeSyncMarker(dir.path, folderId: 'f-123', server: 'http://a');
    final before = current().readAsStringSync();

    expect(writeSyncMarker(dir.path, folderId: 'f-OUTRA'), isFalse);
    expect(current().readAsStringSync(), before, reason: 'byte for byte');
  });

  test('an update keeps markedAt and leaves folderId alone', () {
    writeSyncMarker(dir.path, folderId: 'f-123', server: 'http://a');
    final first = readSyncMarker(dir.path)!.markedAt;

    writeSyncMarker(dir.path, lastSyncAt: DateTime.utc(2026, 11, 5));

    final m = readSyncMarker(dir.path)!;
    expect(m.markedAt, first);
    expect(m.folderId, 'f-123');
    expect(m.server, 'http://a');
    expect(m.lastSyncAt, DateTime.utc(2026, 11, 5));
  });

  test('garbage never throws and never invents a match', () {
    for (final text in [
      'lixo sem dois pontos',
      ':sem chave',
      '# so comentario',
      'folderID:\nserver:',
      'folderID: f-1\r\nserver: http://a\r\n',
      'folderID: f-1\nmarkedAt: nao-e-data\nlastSyncAt: 2026-',
      'folderID: f-1\nchaveDesconhecida: x\nlastSync', // truncated last line
    ]) {
      current().writeAsStringSync(text);
      final m = readSyncMarker(dir.path)!;
      expect(m.existed, isTrue);
      if (text.contains('folderID: f-1')) {
        expect(m.folderId, 'f-1', reason: 'parses what it can: $text');
      }
    }
    // CRLF must not leave a stray \r on the value.
    current().writeAsStringSync('folderID: f-1\r\nserver: http://a\r\n');
    expect(readSyncMarker(dir.path)!.server, 'http://a');
  });
}
