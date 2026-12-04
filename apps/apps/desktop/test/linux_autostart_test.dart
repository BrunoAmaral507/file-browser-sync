import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/autostart/linux_autostart.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('autostart_test_');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  test('disabled by default when no entry file exists', () {
    expect(LinuxAutostart.isEnabled(autostartDir: tempDir), isFalse);
  });

  test('setEnabled(true) creates a valid .desktop entry pointing at this executable', () async {
    await LinuxAutostart.setEnabled(true, autostartDir: tempDir);

    expect(LinuxAutostart.isEnabled(autostartDir: tempDir), isTrue);
    final entry = File(
      '${tempDir.path}/io.github.brunoamaral507.filebrowsersync.desktop',
    ).readAsStringSync();
    expect(entry, contains('Type=Application'));
    expect(
      entry,
      contains('Exec="${Platform.resolvedExecutable}" --background'),
    );
  });

  test('setEnabled(false) removes an existing entry', () async {
    await LinuxAutostart.setEnabled(true, autostartDir: tempDir);
    expect(LinuxAutostart.isEnabled(autostartDir: tempDir), isTrue);

    await LinuxAutostart.setEnabled(false, autostartDir: tempDir);
    expect(LinuxAutostart.isEnabled(autostartDir: tempDir), isFalse);
  });

  test(
    'setEnabled(false) is a no-op (not an error) when nothing was enabled',
    () async {
      await LinuxAutostart.setEnabled(false, autostartDir: tempDir);
      expect(LinuxAutostart.isEnabled(autostartDir: tempDir), isFalse);
    },
  );
}
