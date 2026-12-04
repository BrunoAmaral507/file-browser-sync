// Exercises the real registry calls, against a throwaway key — never the
// real Software\Classes, which would change what this machine opens on a
// double-click.
@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/desktop/placeholder_opener.dart';
import 'package:fbsync_desktop/src/sync/on_demand.dart';

// A root of its own, for the same reason as in windows_autostart_test.dart:
// test files run side by side and each tearDown deletes its whole root.
const _testRoot = r'HKCU\Software\FileBrowserSyncTestClasses';
const _testClasses = r'HKCU\Software\FileBrowserSyncTestClasses\Classes';

String? _defaultValue(String key) {
  final result = Process.runSync('reg', ['query', key, '/ve']);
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

  test('the placeholder extension points at this app', () async {
    await registerWindowsPlaceholderType(classesKey: _testClasses);

    expect(
      _defaultValue('$_testClasses\\$placeholderSuffix'),
      'FileBrowserSync.Placeholder',
    );
    // The command is what the double-click actually runs: the executable
    // quoted (its folder has a space) and "%1" quoted too, or a placeholder
    // whose name has a space would arrive split in two.
    final command = _defaultValue(
      '$_testClasses\\FileBrowserSync.Placeholder\\shell\\open\\command',
    );
    expect(command, '"${Platform.resolvedExecutable}" "%1"');
    expect(
      _defaultValue('$_testClasses\\FileBrowserSync.Placeholder'),
      contains('somente no servidor'),
    );
  });

  test('registering again changes nothing (it is read back first)', () async {
    await registerWindowsPlaceholderType(classesKey: _testClasses);
    final before = _defaultValue(
      '$_testClasses\\FileBrowserSync.Placeholder\\shell\\open\\command',
    );
    await registerWindowsPlaceholderType(classesKey: _testClasses);
    expect(
      _defaultValue(
        '$_testClasses\\FileBrowserSync.Placeholder\\shell\\open\\command',
      ),
      before,
    );
  });
}
