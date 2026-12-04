import 'dart:convert';
import 'dart:io';

import 'package:fbsync_mobile/src/session/session_provider.dart';
import 'package:fbsync_mobile/src/widgets/app_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(String baseUrl) {
    state = SessionState(
      client: LvApiClient(baseUrl: baseUrl),
      username: 'maria',
    );
  }
}

/// Só o /api/usage/ que o rodapé da gaveta pede.
Future<HttpServer> _server(Map<String, dynamic> usage) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(usage));
    await req.response.close();
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Fora do relógio falso: criado dentro do corpo do teste, o idleTimeout
  /// do HttpServer fica como timer pendente e derruba o teste no fim.
  Future<HttpServer> realServer(
    WidgetTester tester,
    Map<String, dynamic> usage,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(() => _server(usage));
    addTearDown(() => server!.close(force: true));
    return server!;
  }

  Future<void> pumpDrawer(
    WidgetTester tester, {
    required HttpServer server,
    String current = '/arquivos',
  }) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _LoggedIn('http://127.0.0.1:${server.port}'),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: testLocalePt,
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          home: Scaffold(
            drawer: AppDrawer(current: current),
            body: const SizedBox(),
          ),
        ),
      ),
    );
    tester.state<ScaffoldState>(find.byType(Scaffold)).openDrawer();
    // A animação de abrir a gaveta, antes do relógio falso parar em algo.
    await tester.pumpAndSettle();
    // HTTP de verdade (loopback): deixa terminar fora do relógio falso.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    // Deixa vencer o keep-alive do cliente HTTP, senão ele fica como timer
    // pendente e derruba o teste no fim (mesmo truque do trash_screen_test).
    await tester.pump(const Duration(seconds: 20));
  }

  // A ordem da barra lateral da web, mais "Arquivos do servidor": o que a
  // web faz na própria listagem e o app precisa separar do que está aqui.
  const places = [
    'Arquivos',
    'Arquivos do servidor',
    'Lixeira',
    'Outros aparelhos',
    'Minha conta',
  ];

  testWidgets('lists the five places, in order', (tester) async {
    final server = await realServer(tester, {
      'used': 1,
      'total': 10,
      'quota': true,
    });
    await pumpDrawer(tester, server: server);

    for (final label in places) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    final tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((t) => (t.title as Text).data)
        .toList();
    expect(tiles, places);
    // Quem está logado, e onde.
    expect(find.text('maria'), findsOneWidget);
  });

  testWidgets('marks the place you are in', (tester) async {
    final server = await realServer(tester, {
      'used': 1,
      'total': 10,
      'quota': true,
    });
    await pumpDrawer(tester, server: server, current: '/lixeira');

    final selected = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .where((t) => t.selected)
        .map((t) => (t.title as Text).data)
        .toList();
    expect(selected, ['Lixeira']);
  });

  testWidgets('the footer shows the quota, with a bar', (tester) async {
    final server = await realServer(tester, {
      'used': 2 * 1024 * 1024 * 1024,
      'total': 10 * 1024 * 1024 * 1024,
      'quota': true,
    });
    await pumpDrawer(tester, server: server);

    expect(find.textContaining('de 10'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('without a quota it says so, and shows no bar', (tester) async {
    final server = await realServer(tester, {
      'used': 1024,
      'total': 0,
      'quota': false,
    });
    await pumpDrawer(tester, server: server);

    expect(find.textContaining('sem limite de espaço'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
