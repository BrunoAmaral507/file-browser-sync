import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/preferences/app_preferences.dart';

void main() {
  late Directory tempDir;
  late File file;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('app_preferences_test_');
    file = File('${tempDir.path}/preferences.json');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  test(
    'load returns defaults (not throwing) when the file is missing',
    () async {
      final prefs = await AppPreferencesStore(file).load();
      expect(prefs.notifyOnSyncError, isTrue, reason: 'on by default');
    },
  );

  test('round-trips a saved preference through load', () async {
    final store = AppPreferencesStore(file);
    await store.save(const AppPreferences(notifyOnSyncError: false));

    final loaded = await store.load();
    expect(loaded.notifyOnSyncError, isFalse, reason: 'a saved off stays off');
  });

  test('load treats a corrupted file as defaults, not a fatal error', () async {
    await file.parent.create(recursive: true);
    await file.writeAsString('{not valid json');

    final prefs = await AppPreferencesStore(file).load();
    expect(prefs.notifyOnSyncError, isTrue);
  });

  test(
    'save leaves no .tmp file behind (writes via rename, not in place)',
    () async {
      await AppPreferencesStore(file).save(const AppPreferences());
      expect(File('${file.path}.tmp').existsSync(), isFalse);
      expect(file.existsSync(), isTrue);
    },
  );

  test('theme and language default to following the system', () async {
    // A preferences.json from before these settings existed.
    await file.parent.create(recursive: true);
    await file.writeAsString('{"notifyOnSyncError": false}');

    final prefs = await AppPreferencesStore(file).load();
    expect(prefs.themeMode, 'system');
    expect(prefs.language, isNull);
    expect(prefs.notifyOnSyncError, isFalse);
  });

  test('round-trips theme and language; an unknown value is ignored', () async {
    final store = AppPreferencesStore(file);
    await store.save(const AppPreferences(themeMode: 'dark', language: 'en'));
    var loaded = await store.load();
    expect(loaded.themeMode, 'dark');
    expect(loaded.language, 'en');

    await file.writeAsString('{"themeMode": "blue", "language": "fr"}');
    loaded = await store.load();
    expect(loaded.themeMode, 'system');
    expect(loaded.language, isNull);
  });

  test('withLanguage(null) goes back to automatic, keeping the rest', () {
    const prefs = AppPreferences(themeMode: 'light', language: 'en');
    final back = prefs.withLanguage(null);
    expect(back.language, isNull);
    expect(back.themeMode, 'light');
    expect(prefs.copyWith(notifyOnSyncError: false).language, 'en');
  });
}
