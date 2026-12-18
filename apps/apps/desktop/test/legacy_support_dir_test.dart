// The 2026-10-27 rename changed the application ID, and on Linux that IS
// the support directory's name — so a pre-rename install's Syncthing
// identity, folder list and settings sat somewhere the new build never
// looked. The visible damage was that every folder syncing on this
// computer moved to the "Outros aparelhos" screen and the app paired
// again as a new device.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/session/legacy_support_dir.dart';

void main() {
  late Directory root;
  late Directory legacy;
  late Directory current;

  setUp(() {
    root = Directory.systemTemp.createTempSync('fbsync-legacy-');
    legacy = Directory('${root.path}/$legacyApplicationId')
      ..createSync(recursive: true);
    current = Directory('${root.path}/io.github.brunoamaral507.filebrowsersync')
      ..createSync(recursive: true);
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<List<String>> adopt() =>
      adoptLegacySupportDir(current: current, legacy: legacy);

  test('brings the Syncthing home and the settings across', () async {
    Directory('${legacy.path}/syncthing-52f6a619/index-v2')
        .createSync(recursive: true);
    File('${legacy.path}/syncthing-52f6a619/config.xml')
        .writeAsStringSync('<configuration><folder id="x"/></configuration>');
    File('${legacy.path}/preferences.json')
        .writeAsStringSync('{"theme":"dark"}');

    expect(
      await adopt(),
      containsAll(['syncthing-52f6a619', 'preferences.json']),
    );

    expect(
      File('${current.path}/syncthing-52f6a619/config.xml').readAsStringSync(),
      contains('folder id="x"'),
      reason: 'the folder list is what decides "this computer syncs it"',
    );
    expect(
      Directory('${current.path}/syncthing-52f6a619/index-v2').existsSync(),
      isTrue,
    );
    expect(
      File('${current.path}/preferences.json').readAsStringSync(),
      '{"theme":"dark"}',
    );
  });

  test('never overwrites what this build already wrote', () async {
    File('${legacy.path}/preferences.json').writeAsStringSync('antigo');
    File('${current.path}/preferences.json').writeAsStringSync('atual');

    expect(await adopt(), isNot(contains('preferences.json')));
    expect(
      File('${current.path}/preferences.json').readAsStringSync(),
      'atual',
    );
  });

  test('is idempotent and leaves the old directory in place', () async {
    File('${legacy.path}/preferences.json').writeAsStringSync('x');

    expect(await adopt(), ['preferences.json']);
    expect(await adopt(), isEmpty);
    expect(legacy.existsSync(), isTrue, reason: 'never deletes the old data');
  });

  test('does nothing when there is no pre-rename install', () async {
    legacy.deleteSync();
    expect(await adopt(), isEmpty);
  });
}
