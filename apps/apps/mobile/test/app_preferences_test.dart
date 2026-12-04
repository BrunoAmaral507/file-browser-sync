import 'dart:convert';
import 'dart:io';

import 'package:fbsync_mobile/src/preferences/app_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('fbsync-prefs'));
  tearDown(() => dir.deleteSync(recursive: true));

  AppPreferencesStore store() =>
      AppPreferencesStore(File('${dir.path}/preferences.json'));

  test('defaults when there is no file yet', () async {
    final prefs = await store().load();
    expect(prefs.themeMode, 'system');
    expect(prefs.language, isNull);
  });

  test('saves and reads back both choices', () async {
    final s = store();
    await s.save(const AppPreferences(themeMode: 'dark').withLanguage('en'));
    final prefs = await s.load();
    expect(prefs.themeMode, 'dark');
    expect(prefs.language, 'en');
  });

  test('"Automático" is a real choice, not "keep the old one"', () async {
    final s = store();
    await s.save(const AppPreferences(language: 'en'));
    await s.save((await s.load()).withLanguage(null));
    expect((await s.load()).language, isNull);
    // copyWith não mexe no idioma — é withLanguage quem grava um null.
    expect(
      const AppPreferences(language: 'pt')
          .copyWith(themeMode: 'light')
          .language,
      'pt',
    );
  });

  test('a corrupt file reads as the defaults instead of throwing', () async {
    File('${dir.path}/preferences.json').writeAsStringSync('{nao é json');
    final prefs = await store().load();
    expect(prefs.themeMode, 'system');
    expect(prefs.language, isNull);
  });

  test('an unknown value falls back to the default', () async {
    File(
      '${dir.path}/preferences.json',
    ).writeAsStringSync(jsonEncode({'themeMode': 'neon', 'language': 'tlh'}));
    final prefs = await store().load();
    expect(prefs.themeMode, 'system');
    expect(prefs.language, isNull);
  });
}
