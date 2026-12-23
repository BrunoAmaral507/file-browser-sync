import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fbsync_desktop/src/screens/new_folder_dialog.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

Map<String, Object> _dir(String path, List<String> children) => {
  'path': path,
  'name': path.split('/').where((p) => p.isNotEmpty).lastOrNull ?? '',
  'size': 0,
  'modified': '2026-10-14T10:00:00Z',
  'isDir': true,
  'items': [
    for (final c in children)
      {
        'path': '$path$c',
        'name': c,
        'size': 0,
        'modified': '2026-10-14T10:00:00Z',
        'isDir': true,
      },
  ],
};

/// A fake server: / holds teste, which holds scripts (synced) and
/// existente.
LvApiClient _client() => LvApiClient(
  baseUrl: 'http://fake.local',
  httpClient: MockClient((request) async {
    final path = Uri.decodeComponent(request.url.path);
    if (path == '/api/resources/') {
      return http.Response(jsonEncode(_dir('/', ['teste'])), 200);
    }
    if (path == '/api/resources/teste/scripts/') {
      return http.Response(jsonEncode(_dir('/teste/scripts/', [])), 200);
    }
    if (path == '/api/resources/teste/') {
      return http.Response(
        jsonEncode(_dir('/teste/', ['existente', 'scripts'])),
        200,
      );
    }
    if (path == '/api/resources/teste/existente') {
      return http.Response(
        jsonEncode({
          'path': '/teste/existente',
          'name': 'existente',
          'size': 0,
          'modified': '2026-10-14T10:00:00Z',
          'isDir': true,
          'items': [],
        }),
        200,
      );
    }
    return http.Response('404 Not Found', 404);
  }),
);

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: testDelegates,
      supportedLocales: testLocales,
      locale: testLocalePt,
      home: Scaffold(
        body: NewFolderDialog(
          client: _client(),
          syncedServerPaths: const {'teste/scripts'},
        ),
      ),
    ),
  );
}

Future<void> _typeServerPath(WidgetTester tester, String text) async {
  await tester.enterText(
    find.widgetWithText(TextField, 'Nome da pasta no servidor'),
    text,
  );
  // Debounced existence check (400 ms) + the fake request.
  await tester.pump(const Duration(milliseconds: 450));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('says whether the server folder exists or will be created', (
    tester,
  ) async {
    await _open(tester);
    expect(
      find.text(
        'Digite o nome da pasta: se já existir aí, é usada; senão, é criada.',
      ),
      findsOneWidget,
    );

    await _typeServerPath(tester, 'teste/existente');
    expect(find.textContaining('Pasta existente no servidor'), findsOneWidget);

    await _typeServerPath(tester, 'teste/nova');
    expect(find.text('Será criada no servidor.'), findsOneWidget);
  });

  testWidgets('blocks a folder that is, or holds, an already-synced one', (
    tester,
  ) async {
    await _open(tester);
    for (final path in ['teste/scripts', 'teste/scripts/sub']) {
      await _typeServerPath(tester, path);
      expect(
        find.textContaining('já está sincronizada'),
        findsOneWidget,
        reason: path,
      );
    }
    // Holding one is not a dead end: a new subfolder of it is fine.
    await _typeServerPath(tester, 'teste');
    expect(find.textContaining('Escolha outro nome'), findsOneWidget);
  });

  testWidgets('server side is a location plus a name, like "Salvar como"', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Local: seus arquivos (raiz)'), findsOneWidget);

    // teste holds a synced folder: still a fine place for a new one.
    await tester.tap(find.text('Escolher local…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('teste'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Usar "teste"'));
    await tester.pumpAndSettle();
    expect(find.text('Local: teste'), findsOneWidget);

    await _typeServerPath(tester, 'PZServer');
    expect(find.text('/teste/PZServer'), findsOneWidget);
    expect(find.text('Será criada no servidor.'), findsOneWidget);
  });

  testWidgets('picker refuses only a place inside a synced folder', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.text('Escolher local…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('teste'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('scripts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('já está sincronizada'), findsOneWidget);
    final use = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Usar "scripts"'),
    );
    expect(use.onPressed, isNull);
  });

  testWidgets('picker keeps "Criar" beside the name when it shows an error', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.text('Escolher local…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nova pasta aqui'));
    await tester.pumpAndSettle();
    final create = find.widgetWithText(TextButton, 'Criar');
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('Digite um nome para a pasta.'), findsOneWidget);
    expect(
      tester.getTopLeft(create).dy,
      tester
          .getTopLeft(find.widgetWithText(TextField, 'Nome da nova pasta'))
          .dy,
    );
  });

  testWidgets('"Opções avançadas" shows without scrolling at 1000 × 800', (
    tester,
  ) async {
    // The window's minimum size (windows/runner/win32_window.cpp); the
    // title bar takes some of it, hence a bit less than 800.
    tester.view.physicalSize = const Size(1000, 770);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        locale: testLocalePt,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => NewFolderDialog(
                client: _client(),
                syncedServerPaths: const {},
              ),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    final viewport = tester.getRect(find.byType(SingleChildScrollView));
    final advanced = tester.getRect(find.text('Opções avançadas'));
    expect(advanced.bottom, lessThanOrEqualTo(viewport.bottom));
  });

  testWidgets('"Opções avançadas" opens from the top and closes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _open(tester);
    expect(find.byType(DropdownButtonFormField<LvSyncMode>), findsNothing);

    await tester.tap(find.text('Opções avançadas'));
    // Mid-animation the options' first field sits right under the header,
    // at the top of the opening area — it used to be revealed from the
    // middle out, the field drawn above the area's top edge.
    await tester.pump(const Duration(milliseconds: 100));
    final header = tester.getRect(find.text('Opções avançadas'));
    final mode = tester.getRect(
      find.byType(DropdownButtonFormField<LvSyncMode>),
    );
    expect(mode.top, greaterThanOrEqualTo(header.bottom));
    expect(mode.top - header.bottom, lessThan(40));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<LvSyncMode>), findsOneWidget);

    await tester.tap(find.text('Opções avançadas'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<LvSyncMode>), findsNothing);
  });

  testWidgets('"Sincronizar" stays off until both sides are chosen', (
    tester,
  ) async {
    await _open(tester);
    await _typeServerPath(tester, 'teste/nova');
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Sincronizar'),
    );
    expect(button.onPressed, isNull, reason: 'no local folder chosen yet');
  });
}
