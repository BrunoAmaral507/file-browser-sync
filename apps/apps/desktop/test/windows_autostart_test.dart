// Exercises the real registry calls, against a throwaway key — never the
// real Run key, which would change what this machine launches at logon.
@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/autostart/autostart.dart';
import 'package:fbsync_desktop/src/autostart/windows_autostart.dart';

// A root of its own: `flutter test` runs test files side by side, and this
// file's tearDown deletes everything under its root — with one shared root it
// would wipe the file-association test's keys mid-run.
const _testRoot = r'HKCU\Software\FileBrowserSyncTestAutostart';
const _testRunKey = r'HKCU\Software\FileBrowserSyncTestAutostart\Run';

String? _readValue() {
  final result = Process.runSync('reg', [
    'query',
    _testRunKey,
    '/v',
    'FileBrowserSync',
  ]);
  if (result.exitCode != 0) return null;
  for (final line in '${result.stdout}'.split('\n')) {
    final at = line.indexOf('REG_SZ');
    if (at >= 0) return line.substring(at + 'REG_SZ'.length).trim();
  }
  return null;
}

void main() {
  tearDown(() {
    Process.runSync('reg', ['delete', _testRoot, '/f']);
  });

  test('off until something turns it on', () {
    expect(WindowsAutostart.isEnabled(runKey: _testRunKey), isFalse);
  });

  test('on writes the quoted executable with --background', () async {
    await WindowsAutostart.setEnabled(true, runKey: _testRunKey);
    expect(WindowsAutostart.isEnabled(runKey: _testRunKey), isTrue);
    // Read back from the registry, not from what we passed in: this is where
    // the quoting around a path with spaces ("Program Files") would be lost,
    // and Windows would launch nothing at logon.
    expect(
      _readValue(),
      WindowsAutostart.commandFor(Platform.resolvedExecutable),
    );
    expect(_readValue(), startsWith('"'));
    expect(_readValue(), endsWith('" --background'));
  });

  test('off removes the value, and doing it twice is fine', () async {
    await WindowsAutostart.setEnabled(true, runKey: _testRunKey);
    await WindowsAutostart.setEnabled(false, runKey: _testRunKey);
    expect(WindowsAutostart.isEnabled(runKey: _testRunKey), isFalse);
    expect(_readValue(), isNull);
    await WindowsAutostart.setEnabled(false, runKey: _testRunKey);
    expect(WindowsAutostart.isEnabled(runKey: _testRunKey), isFalse);
  });

  test('the app asks Autostart, which answers for this system', () {
    expect(Autostart.isSupported, isTrue);
  });

  // The installer records the answer to "Iniciar o File Browser Sync quando eu
  // entrar no Windows" and the app applies it at the first signed-in start. If
  // this read ever stopped working, applyDefaultAutostart would turn autostart
  // on for someone who deliberately left that box unchecked.
  group('installerChoice', () {
    const settings = r'HKCU\Software\FileBrowserSyncTestAutostart\Settings';

    void write(int value) {
      Process.runSync('reg', [
        'add',
        settings,
        '/v',
        'StartWithWindows',
        '/t',
        'REG_DWORD',
        '/d',
        '$value',
        '/f',
      ]);
    }

    test('nobody asked: null, and the app decides for itself', () {
      expect(WindowsAutostart.installerChoice(settingsKey: settings), isNull);
    });

    test('marked: true', () {
      write(1);
      expect(WindowsAutostart.installerChoice(settingsKey: settings), isTrue);
    });

    test('left unchecked: false, not null — "no" is an answer too', () {
      write(0);
      expect(WindowsAutostart.installerChoice(settingsKey: settings), isFalse);
    });
  });
}
