import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';

// Regression: SyncCoordinator.homeDir used to be the same fixed path
// regardless of which server the user logged into — logging into server B
// after having paired with server A left ensureReady() seeing server A's
// ".fbsync-paired-with-server" marker and skipping pairing, even though the
// local Syncthing engine never registered server B's real device ID. Any
// folder created after that was shared with a device the local engine
// doesn't know, and sync failed silently. homeDirSuffixForServer is what
// session_provider.dart now folds into homeDir to give each server its own
// pairing state — these are the properties that fix depends on.
void main() {
  test('is deterministic for the same server address', () {
    expect(
      homeDirSuffixForServer('https://nuvem.minhacasa.com'),
      homeDirSuffixForServer('https://nuvem.minhacasa.com'),
    );
  });

  test('differs between different server addresses', () {
    expect(
      homeDirSuffixForServer('https://servidor-a.example.com'),
      isNot(homeDirSuffixForServer('https://servidor-b.example.com')),
    );
  });

  test(
    'is case- and whitespace-insensitive (same server typed differently)',
    () {
      expect(
        homeDirSuffixForServer('  HTTPS://Nuvem.MinhaCasa.com  '),
        homeDirSuffixForServer('https://nuvem.minhacasa.com'),
      );
    },
  );

  test('is safe to use as a directory name segment', () {
    final suffix = homeDirSuffixForServer('https://nuvem.minhacasa.com:8443/x');
    expect(suffix, matches(RegExp(r'^[a-f0-9]+$')));
    expect(suffix, isNotEmpty);
  });

  test('a second account on this computer gets its own directory; the first '
      'keeps the one from before', () {
    final base = Directory.systemTemp.createTempSync('home_dir_');
    addTearDown(() => base.deleteSync(recursive: true));
    const url = 'https://nuvem.casa.com';
    String dir(String user) => homeDirForAccount(base.path, url, user);
    final before = Directory(
      '${base.path}/syncthing-${homeDirSuffixForServer(url)}',
    )..createSync();

    expect(dir('ana'), before.path);
    expect(dir('bia'), isNot(before.path));
    expect(dir('bia'), dir('bia'));
    expect(dir('ana'), before.path);
  });
}
