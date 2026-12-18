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
    find.widgetWithText(TextField, 'Pasta no servidor'),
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
      find.text('Escolha uma pasta existente ou digite o nome de uma nova.'),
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
    expect(find.textContaining('subpasta nova dela'), findsOneWidget);
  });

  testWidgets(
    'picker offers a new subfolder of a folder holding a synced one',
    (tester) async {
      String? picked = 'not popped';
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          locale: testLocalePt,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showDialog<String>(
                context: context,
                builder: (_) => ServerFolderPicker(
                  client: _client(),
                  syncedServerPaths: const {'teste/scripts'},
                  suggestedName: 'PZServer',
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('teste'));
      await tester.pumpAndSettle();

      expect(find.textContaining('dentro desta'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Usar "teste/PZServer"'),
      );
      await tester.pumpAndSettle();
      expect(picked, 'teste/PZServer');
    },
  );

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
