import 'dart:ui';

import 'package:fbsync_mobile/src/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

void main() {
  test('automatic follows an English system, anything else is Portuguese', () {
    expect(
      resolveAppLocale(null, const Locale('en', 'US')),
      const Locale('en'),
    );
    expect(
      resolveAppLocale(null, const Locale('fr', 'FR')),
      const Locale('pt', 'BR'),
    );
    expect(
      resolveAppLocale(null, const Locale('pt', 'PT')),
      const Locale('pt', 'BR'),
    );
  });

  test('a chosen language wins over the system', () {
    expect(
      resolveAppLocale('pt', const Locale('en')),
      const Locale('pt', 'BR'),
    );
    expect(
      resolveAppLocale('en', const Locale('pt', 'BR')),
      const Locale('en'),
    );
  });

  test('applyAppLocale switches app strings and the shared sync wording', () {
    addTearDown(() => applyAppLocale(const Locale('pt', 'BR')));
    applyAppLocale(const Locale('en'));
    expect(appStrings.prefsTheme, 'Theme');
    expect(LvCopyLanguage.current, LvCopyLanguage.en);
    applyAppLocale(const Locale('pt', 'BR'));
    expect(appStrings.prefsTheme, 'Tema');
    expect(LvCopyLanguage.current, LvCopyLanguage.pt);
  });

  test('the strings outside widgets follow the language too', () {
    addTearDown(() => applyAppLocale(const Locale('pt', 'BR')));
    applyAppLocale(const Locale('en'));
    // A notificação do isolate do WorkManager e os avisos dos motores.
    expect(appStrings.bgFailureTitle, 'Syncing is not happening');
    expect(appStrings.statusUpToDate, 'Up to date');
    expect(appStrings.engineFolderMissing, 'Local folder not found.');
  });
}
