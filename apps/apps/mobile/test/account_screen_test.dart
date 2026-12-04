import 'package:fbsync_mobile/src/preferences/app_preferences.dart';
import 'package:fbsync_mobile/src/preferences/preferences_provider.dart';
import 'package:fbsync_mobile/src/screens/account_screen.dart';
import 'package:flutter/material.dart';
import 'package:fbsync_mobile/src/session/session_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

/// O notifier de verdade lê o disco (path_provider não responde sob
/// `flutter test`); aqui só o que foi escolhido importa.
class _InMemoryPreferences extends AppPreferencesNotifier {
  _InMemoryPreferences(AppPreferences prefs) {
    state = prefs;
  }

  @override
  Future<void> setLanguage(String? language) async {
    state = state.withLanguage(language);
  }

  @override
  Future<void> setThemeMode(String mode) async {
    state = state.copyWith(themeMode: mode);
  }
}

/// A tela mostra o nome de quem está logado na linha "Sair da conta".
class _LoggedIn extends SessionNotifier {
  _LoggedIn() {
    state = SessionState(
      client: LvApiClient(baseUrl: 'http://127.0.0.1:1'),
      username: 'maria',
    );
  }
}

void main() {
  Future<_InMemoryPreferences> pump(
    WidgetTester tester, {
    AppPreferences prefs = const AppPreferences(),
    Locale locale = testLocalePt,
  }) async {
    final notifier = _InMemoryPreferences(prefs);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWith((ref) => notifier),
          sessionProvider.overrideWith((ref) => _LoggedIn()),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return notifier;
  }

  testWidgets('shows the two choices with what is in use now', (tester) async {
    await pump(tester);
    expect(find.text('Minha conta'), findsOneWidget);
    expect(find.text('Idioma'), findsOneWidget);
    expect(find.text('Tema'), findsOneWidget);
    // Os dois começam em "Automático".
    expect(find.text('Automático'), findsNWidgets(2));
  });

  testWidgets('choosing English saves "en"', (tester) async {
    final prefs = await pump(tester);
    await tester.tap(find.text('Idioma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(prefs.state.language, 'en');
  });

  testWidgets('choosing Escuro saves "dark"', (tester) async {
    final prefs = await pump(tester);
    await tester.tap(find.text('Tema'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Escuro').last);
    await tester.pumpAndSettle();
    expect(prefs.state.themeMode, 'dark');
  });

  testWidgets('going back to "Automático" clears the saved language', (
    tester,
  ) async {
    final prefs = await pump(
      tester,
      prefs: const AppPreferences(language: 'en'),
    );
    await tester.tap(find.text('Idioma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automático').last);
    await tester.pumpAndSettle();
    expect(prefs.state.language, isNull);
  });

  testWidgets('in English the screen is in English', (tester) async {
    await pump(tester, locale: testLocaleEn);
    expect(find.text('My account'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
  });

  testWidgets('"Sair da conta" lives here now, and asks before', (
    tester,
  ) async {
    await pump(tester);
    // Quem vai sair, dito por extenso.
    expect(find.text('Sair da conta'), findsOneWidget);
    expect(find.text('maria'), findsOneWidget);

    await tester.tap(find.text('Sair da conta'));
    await tester.pumpAndSettle();
    expect(find.text('Sair da conta?'), findsOneWidget);
    expect(find.textContaining('"maria"'), findsOneWidget);

    // Desistir não desloga.
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Sair da conta?'), findsNothing);
  });
}
