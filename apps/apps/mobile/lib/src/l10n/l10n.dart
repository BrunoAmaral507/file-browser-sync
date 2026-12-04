import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../../l10n/app_localizations.dart';
import '../preferences/preferences_provider.dart';

export '../../l10n/app_localizations.dart';

const appLocales = [Locale('pt', 'BR'), Locale('en')];

/// O idioma do app: o escolhido em Preferências, senão o do sistema quando
/// for inglês, senão português (também para sistemas em qualquer outro).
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

/// Os textos no idioma atual, para código sem BuildContext (notificações,
/// motores de sincronização). Widgets usam `context.l10n`, que também os
/// reconstrói quando o idioma muda.
AppLocalizations get appStrings => _current;
AppLocalizations _current = lookupAppLocalizations(const Locale('pt', 'BR'));

/// Chamado pelo main() sempre que [appLocaleProvider] muda, e pelo isolate
/// do WorkManager no começo de cada passada: troca junto o texto
/// compartilhado de sincronização (lv_api_client).
void applyAppLocale(Locale locale) {
  _current = lookupAppLocalizations(locale);
  LvCopyLanguage.current = locale.languageCode == 'en'
      ? LvCopyLanguage.en
      : LvCopyLanguage.pt;
}

extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
