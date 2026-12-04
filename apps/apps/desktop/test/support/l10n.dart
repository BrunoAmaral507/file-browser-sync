import 'package:flutter/widgets.dart';
import 'package:fbsync_desktop/src/l10n/l10n.dart';

/// What every test MaterialApp needs for `context.l10n`. Portuguese, so the
/// `find.text('…')` of the tests keep matching; pass [testLocaleEn] to check
/// the English side.
const testDelegates = AppLocalizations.localizationsDelegates;
const testLocales = AppLocalizations.supportedLocales;
const testLocalePt = Locale('pt', 'BR');
const testLocaleEn = Locale('en');
