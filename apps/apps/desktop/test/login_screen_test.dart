import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:fbsync_desktop/src/screens/login_screen.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'package:fbsync_desktop/src/theme/app_theme.dart';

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
    theme: AppTheme.light(),
    home: const LoginScreen(),
  ),
);

class _FailingNotifier extends _StateNotifier {
  _FailingNotifier(super.initial, this.error);

  final Object error;

  @override
  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
    required bool remember,
  }) async => throw error;
}

void main() {
  // The test font is a square per letter: every line would wrap early, and
  // the height measured below would not be the real one.
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
        'material_fonts';
    for (final family in ['Roboto', 'Segoe UI']) {
      final loader = FontLoader(family);
      for (final weight in ['regular', 'medium', 'bold']) {
        final bytes = File('$fonts/roboto-$weight.ttf').readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    }
  });

  // The smallest window is 1000 x 800 with its title bar (win32_window.cpp),
  // so about 761 px of content.
  testWidgets(
    'every warning at once still fits the smallest window without scrolling',
    (tester) async {
      tester.view.physicalSize = const Size(984, 761);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          sessionProvider.overrideWith(
            (ref) => _FailingNotifier(
              const SessionState(
                restoringServer: 'http://nuvem.minhacasa.com',
                restoreProblem:
                    'Não foi possível conectar a nuvem.minhacasa.com. '
                    'Sua sessão continua salva.',
              ),
              LvApiException(404, ''),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(_screenWith(container));

      double overflow() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(SingleChildScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .maxScrollExtent;

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'http://nuvem.minhacasa.com');
      await tester.enterText(fields.at(1), 'a');
      await tester.enterText(fields.at(2), 'a');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Não há um File Browser Sync'),
        findsOneWidget,
      );
      expect(find.textContaining('Sem criptografia'), findsOneWidget);
      expect(overflow(), 0);

      // The other way to grow it: "Obrigatório" under the empty fields.
      await tester.enterText(fields.at(1), '');
      await tester.enterText(fields.at(2), '');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.text('Obrigatório'), findsNWidgets(2));
      expect(overflow(), 0);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  for (final (error, message) in [
    (LvApiException(403, ''), 'Usuário ou senha incorretos.'),
    (LvApiException(404, ''), 'Não há um File Browser Sync nesse endereço'),
    (LvApiException(405, ''), 'Não há um File Browser Sync nesse endereço'),
    (LvApiException(429, ''), 'Muitas tentativas seguidas'),
    (LvApiException(502, ''), 'O servidor teve um problema'),
    (
      const SocketException('no host'),
      'Confira o endereço digitado e a sua conexão.',
    ),
  ]) {
    testWidgets('a login that fails with $error says why', (tester) async {
      final container = ProviderContainer(
        overrides: [
          sessionProvider.overrideWith(
            (ref) => _FailingNotifier(const SessionState(), error),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(_screenWith(container));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'https://outro.example');
      await tester.enterText(fields.at(1), 'ana');
      await tester.enterText(fields.at(2), 'x');
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);
    });
  }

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
