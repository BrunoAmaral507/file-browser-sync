import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../../l10n/app_localizations.dart';
import '../preferences/preferences_provider.dart';

export '../../l10n/app_localizations.dart';

const appLocales = [Locale('pt', 'BR'), Locale('en')];

/// The app's language: the one chosen in Conta, else the system's when it
/// is English, else Portuguese (also for systems in any other language).
Locale resolveAppLocale(String? chosen, Locale system) {
  final code = chosen ?? system.languageCode;
  return code == 'en' ? const Locale('en') : const Locale('pt', 'BR');
}

final appLocaleProvider = Provider<Locale>(
  (ref) => resolveAppLocale(
    ref.watch(appPreferencesProvider.select((p) => p.language)),
    PlatformDispatcher.instance.locale,
  ),
);

/// The strings in the app's current language, for code with no
/// BuildContext (notifications, the tray menu, background services).
/// Widgets use `context.l10n`, which also rebuilds them on a change.
AppLocalizations get appStrings => _current;
AppLocalizations _current = lookupAppLocalizations(const Locale('pt', 'BR'));

/// Called by main() whenever [appLocaleProvider] changes: also switches the
/// shared sync wording (lv_api_client). The Android app has its own copy of
/// this file and does the same.
void applyAppLocale(Locale locale) {
  _current = lookupAppLocalizations(locale);
  LvCopyLanguage.current = locale.languageCode == 'en'
      ? LvCopyLanguage.en
      : LvCopyLanguage.pt;
}

extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
