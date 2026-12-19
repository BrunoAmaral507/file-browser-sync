import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_mobile/src/screens/trash_screen.dart';
import 'package:fbsync_mobile/src/session/session_provider.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(String baseUrl) {
    state = SessionState(
      client: LvApiClient(baseUrl: baseUrl),
      username: 'u',
    );
  }
}

/// A local stand-in for the server's Lixeira endpoints.
Future<HttpServer> _server({
  required List<Map<String, dynamic>> trash,
  required int used,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final Object body = switch (req.uri.path) {
      '/api/sync/trash' => trash,
      '/api/sync/retention' => {
        'policy': {'keepPerFile': 5, 'countsTowardQuota': true},
        'versions': 1,
        'bytes': 100,
        'deletedFiles': trash.length,
      },
      _ => {'used': used, 'total': 1000, 'quota': true},
    };
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    await req.response.close();
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpTrash(WidgetTester tester, HttpServer server) async {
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
        child: const MaterialApp(
          locale: testLocalePt,
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          home: TrashScreen(),
        ),
      ),
    );
    // Real (loopback) HTTP: let it finish outside the fake clock.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
  }

  testWidgets('lists what was deleted and warns when it fills the quota', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(
      () => _server(
        trash: [
          {
            'folderId': 'f',
            'folderLabel': 'Fotos',
            'path': 'ferias/praia.jpg',
            'versions': 1,
            'latestTaken': DateTime.now().toUtc().toIso8601String(),
            'latestSize': 2048,
          },
        ],
        used: 950,
      ),
    );
    addTearDown(() => server!.close());

    await pumpTrash(tester, server!);

    expect(find.text('praia.jpg'), findsOneWidget);
    expect(find.textContaining('Fotos / ferias'), findsOneWidget);
    expect(find.textContaining('Sua cota está quase cheia'), findsOneWidget);
    expect(find.byTooltip('Esvaziar lixeira'), findsOneWidget);

    expect(find.text('Restaurar'), findsOneWidget);
    await tester.tap(find.byTooltip('Opções'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir definitivamente'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20)); // the client's timeouts
  });

  testWidgets('70 thousand items: the end is one jump away', (tester) async {
    HttpOverrides.global = null;
    final taken = DateTime.now().toUtc().toIso8601String();
    final server = await tester.runAsync(
      () => _server(
        trash: [
          for (var i = 0; i < 70000; i++)
            {
              'folderId': 'f',
              'folderLabel': 'Fotos',
              'path': 'ultranet/f$i.txt',
              'versions': 1,
              'latestTaken': taken,
              'latestSize': 10,
            },
        ],
        used: 10,
      ),
    );
    addTearDown(() => server!.close());
    await pumpTrash(tester, server!);

    // Rows of one height: the list knows where the last one is without
    // laying out the 70 thousand before it (that froze a fast scroll).
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(find.text('f69999.txt'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20)); // the client's timeouts
  });

  testWidgets('an empty Lixeira says so, with no warning while there is room', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(() => _server(trash: [], used: 100));
    addTearDown(() => server!.close());

    await pumpTrash(tester, server!);

    expect(find.textContaining('A lixeira está vazia'), findsOneWidget);
    expect(find.textContaining('Sua cota está quase cheia'), findsNothing);
    expect(find.byTooltip('Esvaziar lixeira'), findsNothing);
    await tester.pump(const Duration(seconds: 20)); // the client's timeouts
  });
}
