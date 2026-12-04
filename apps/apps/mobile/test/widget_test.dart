import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'package:fbsync_mobile/main.dart';
import 'package:fbsync_mobile/src/session/credential_store.dart';
import 'package:fbsync_mobile/src/preferences/app_preferences.dart';
import 'package:fbsync_mobile/src/preferences/preferences_provider.dart';
import 'package:fbsync_mobile/src/session/session_provider.dart';

/// Nothing saved — a first start.
class _EmptyCredentialStore extends CredentialStore {
  @override
  Future<StoredCredentials?> load() async => null;
}

/// Uma sessão aberta, sem servidor de verdade: a listagem falha e a tela
/// mostra o erro, que é o bastante para conferir a barra de cima.
class _SignedIn extends SessionNotifier {
  _SignedIn() {
    state = SessionState(
      client: LvApiClient(baseUrl: 'http://127.0.0.1:1'),
      username: 'maria',
    );
  }
}

/// Preferências fixas: o notifier de verdade leria o disco (path_provider
/// não responde sob `flutter test`) e o idioma do ambiente de teste é
/// en_US, que mudaria os textos procurados abaixo.
class _FixedPreferences extends AppPreferencesNotifier {
  _FixedPreferences(AppPreferences prefs) {
    state = prefs;
  }
}

void main() {
  testWidgets('with nothing saved, the app opens on the login form', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            (ref) => SessionNotifier(credentialStore: _EmptyCredentialStore()),
          ),
          appPreferencesProvider.overrideWith(
            (ref) => _FixedPreferences(const AppPreferences(language: 'pt')),
          ),
        ],
        child: const LeviaMobileApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('File Browser Sync'), findsOneWidget);
    expect(find.text('Levia'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Entrar'), findsOneWidget);
  });

  testWidgets('in English the login form is in English', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            (ref) => SessionNotifier(credentialStore: _EmptyCredentialStore()),
          ),
          appPreferencesProvider.overrideWith(
            (ref) => _FixedPreferences(const AppPreferences(language: 'en')),
          ),
        ],
        child: const LeviaMobileApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Entrar'), findsNothing);
  });

  testWidgets('the app opens on this phone\'s folders, menu on the left', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith((ref) => _SignedIn()),
          appPreferencesProvider.overrideWith(
            (ref) => _FixedPreferences(const AppPreferences(language: 'pt')),
          ),
        ],
        child: const LeviaMobileApp(),
      ),
    );
    // Sem pumpAndSettle: a listagem fica rodando o spinner (o servidor
    // falso não responde), e a barra de cima já está no primeiro quadro.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byTooltip('Abrir menu'), findsOneWidget);
    // Arquivos é o que está NESTE celular, não o servidor: o navegador do
    // servidor virou um lugar próprio da gaveta.
    expect(find.text('Arquivos'), findsOneWidget);
    expect(
      find.widgetWithText(FloatingActionButton, 'Nova pasta'),
      findsOneWidget,
    );
    // O ⋮ que ficava à direita não existe mais em lugar nenhum da barra.
    expect(find.byTooltip('Mais opções'), findsNothing);

    // Deixa vencer os tempos de espera do cliente HTTP.
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('the saved theme is the one the app opens with', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(
            (ref) => SessionNotifier(credentialStore: _EmptyCredentialStore()),
          ),
          appPreferencesProvider.overrideWith(
            (ref) => _FixedPreferences(const AppPreferences(themeMode: 'dark')),
          ),
        ],
        child: const LeviaMobileApp(),
      ),
    );
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
  });
}
