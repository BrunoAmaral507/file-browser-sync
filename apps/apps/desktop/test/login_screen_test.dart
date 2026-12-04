import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:fbsync_desktop/src/screens/login_screen.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

/// Simulates a successful login without touching the network — real
/// SessionNotifier.login() makes a real HTTP call, which this suite
/// shouldn't need just to check where LoginScreen navigates afterward.
class _FakeSessionNotifier extends SessionNotifier {
  @override
  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
    required bool remember,
  }) async {
    state = SessionState(
      client: LvApiClient(baseUrl: serverUrl),
      username: username,
    );
  }
}

/// A notifier frozen in one state — what the screen shows for it is all
/// these tests look at.
class _StateNotifier extends SessionNotifier {
  _StateNotifier(SessionState initial) {
    state = initial;
  }

  int retries = 0;

  @override
  Future<void> restore() async => retries++;
}

Widget _screenWith(
  ProviderContainer container, {
  Locale locale = testLocalePt,
}) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    localizationsDelegates: testDelegates,
    supportedLocales: testLocales,
    locale: locale,
    home: const LoginScreen(),
  ),
);

void main() {
  testWidgets('warns when http would carry the password over the internet', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _StateNotifier(const SessionState()),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(_screenWith(container));
    await tester.pumpAndSettle();
    final server = find.byType(TextFormField).first;
    final warning = find.textContaining('Sem criptografia');

    await tester.enterText(server, 'http://nuvem.minhacasa.com');
    await tester.pump();
    expect(warning, findsOneWidget);

    await tester.enterText(server, 'http://192.168.10.20:8880');
    await tester.pump();
    expect(warning, findsNothing, reason: 'rede local');

    await tester.enterText(server, 'https://nuvem.minhacasa.com');
    await tester.pump();
    expect(warning, findsNothing);
  });

  testWidgets('speaks English when the app language is English', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _StateNotifier(const SessionState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_screenWith(container, locale: testLocaleEn));
    await tester.pumpAndSettle();

    expect(find.text('Server address'), findsOneWidget);
    expect(find.text('Stay signed in'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Entrar'), findsNothing);
  });

  testWidgets('a successful login lands on a route that actually exists', (
    tester,
  ) async {
    // VULNERABLE regression this guards against: LoginScreen._submit()
    // used to navigate to '/arquivos' after a successful login — a route
    // that stopped existing once the Arquivos tab was removed in favor of
    // Sincronização. That crashed with GoException("no routes for
    // location: /arquivos") on every manual login; the restore()-driven
    // redirect in router.dart was fixed separately (see router_test.dart)
    // and never shared this literal, so the bug lived on here unnoticed.
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith((ref) => _FakeSessionNotifier()),
      ],
    );
    addTearDown(container.dispose);

    final router = GoRouter(
      initialLocation: '/login',
      routes: [
        GoRoute(
          path: '/login',
          builder: (context, state) => const LoginScreen(),
        ),
        GoRoute(
          path: '/sincronizacao',
          builder: (context, state) => const Text('Sincronização'),
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          locale: testLocalePt,
          routerConfig: router,
        ),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'http://localhost:8880');
    await tester.enterText(fields.at(1), 'admin');
    await tester.enterText(fields.at(2), 'senha');

    final submitButton = find.widgetWithText(FilledButton, 'Entrar');
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Sincronização'), findsOneWidget);
  });

  testWidgets('the opening screen says what it is doing, and when it is slow', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _StateNotifier(
            const SessionState(
              isRestoring: true,
              restoringServer: 'http://localhost:8880',
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_screenWith(container));

    expect(find.text('Abrindo sua sessão…'), findsOneWidget);
    expect(find.text('em localhost:8880'), findsOneWidget);
    expect(
      find.text('O servidor está demorando para responder.'),
      findsNothing,
    );
    expect(find.byType(TextFormField), findsNothing);

    await tester.pump(OpeningView.slowAfter);

    expect(
      find.text('O servidor está demorando para responder.'),
      findsOneWidget,
    );
  });

  testWidgets('an unreachable server offers a retry with the form ready', (
    tester,
  ) async {
    final notifier = _StateNotifier(
      const SessionState(
        restoringServer: 'http://localhost:8880',
        restoreProblem:
            'Não foi possível conectar a localhost:8880. '
            'Sua sessão continua salva.',
      ),
    );
    final container = ProviderContainer(
      overrides: [sessionProvider.overrideWith((ref) => notifier)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_screenWith(container));

    expect(find.textContaining('Sua sessão continua salva.'), findsOneWidget);
    final server = tester.widget<TextFormField>(
      find.byType(TextFormField).first,
    );
    expect(server.controller?.text, 'localhost:8880');

    await tester.tap(find.text('Tentar de novo'));
    expect(notifier.retries, 1);
  });
}
