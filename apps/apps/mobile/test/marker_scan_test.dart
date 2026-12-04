import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/sync/marker_scan.dart';
import 'package:fbsync_mobile/src/sync/sync_marker.dart';

// The scan returns the platform's own paths, separated by backslashes on
// Windows — where these tests also run now that the Android toolchain
// lives on that machine.
String slashes(String? path) => (path ?? '').replaceAll('\\', '/');

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('fbsync-scan-'));
  tearDown(() => root.deleteSync(recursive: true));

  Directory mark(String relative, String folderId) {
    final d = Directory('${root.path}/$relative')..createSync(recursive: true);
    writeSyncMarker(d.path, folderId: folderId, server: 'http://nuvem.local');
    return d;
  }

  test('finds marked folders at different depths', () async {
    mark('DCIM/Camera', 'f-fotos');
    mark('Documentos', 'f-docs');
    Directory('${root.path}/Download').createSync();

    final found = await findMarkedFolders(root);

    expect(found.keys.toSet(), {'f-fotos', 'f-docs'});
    expect(slashes(found['f-fotos']), endsWith('DCIM/Camera'));
  });

  test('stops at maxDepth', () async {
    mark('a/b/c/d/e/f/fundo', 'f-fundo');

    expect(await findMarkedFolders(root, maxDepth: 3), isEmpty);
    expect(
      (await findMarkedFolders(root, maxDepth: 8)).keys,
      contains('f-fundo'),
    );
  });

  test('never walks into Android/ or hidden directories', () async {
    mark('Android/data/algum.app/files', 'f-escondida');
    mark('.oculta/dentro', 'f-oculta');

    expect(await findMarkedFolders(root, maxDepth: 8), isEmpty);
  });

  test('a copy of a synced folder loses to the shallower original', () async {
    mark('Documentos', 'f-docs');
    mark('Download/backup/Documentos', 'f-docs');

    final found = await findMarkedFolders(root);

    expect(slashes(found['f-docs']), endsWith('/Documentos'));
    expect(found['f-docs'], isNot(contains('backup')));
  });

  test('an empty marker identifies nothing', () async {
    final d = Directory('${root.path}/Antiga')..createSync();
    File('${d.path}/$markerName').createSync();

    expect(await findMarkedFolders(root), isEmpty);
  });

  test('giving up on the budget returns what it already found', () async {
    mark('Documentos', 'f-docs');

    // Zero budget: the deadline is already past on the first check.
    expect(await findMarkedFolders(root, budget: Duration.zero), isEmpty);
  });
}
