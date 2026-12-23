import 'dart:io';

import 'package:fbsync_mobile/src/screens/server_folder_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/folders.dart';
import 'support/l10n.dart';

void main() {
  ServerFolderChoice? picked;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  /// Opens the picker over "Testes/Album" (synced) and "Fotos".
  Future<void> open(WidgetTester tester) async {
    HttpOverrides.global = null;
    picked = null;
    final server = (await tester.runAsync(() => FakeServer.start([])))!;
    addTearDown(server.close);
    server.tree = {
      '/': ['Fotos/', 'Testes/', '.oculta/', 'solto.txt'],
      '/Fotos/': ['Viagem/'],
      '/Fotos/Viagem/': [],
      '/Testes/': ['Album/'],
      '/Testes/Album/': [],
    };
    await tester.pumpWidget(
      MaterialApp(
        locale: testLocalePt,
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await Navigator.of(context).push(
              MaterialPageRoute<ServerFolderChoice>(
                builder: (_) => ServerFolderPicker(
                  files: FilesApi(LvApiClient(baseUrl: server.baseUrl)),
                  synced: const {'Testes/Album'},
                  suggestedName: 'Camera',
                ),
              ),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tap(tester, 'abrir');
  }

  VoidCallback? button(WidgetTester tester, String text) => tester
      .widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(text),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      )
      .onPressed;

  testWidgets('uses a folder found by browsing', (tester) async {
    await open(tester);
    expect(find.text('.oculta'), findsNothing);
    expect(find.text('solto.txt'), findsNothing);
    await tap(tester, 'Fotos');
    await tap(tester, 'Viagem');
    await tap(tester, 'Usar "Viagem"');
    expect(picked, (path: 'Fotos/Viagem', isNew: false));
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('a new folder starts with the phone folder name', (tester) async {
    await open(tester);
    await tap(tester, 'Fotos');
    await tap(tester, 'Nova pasta aqui');
    // Taken here: no silent merge, no typo made into another folder.
    await tester.enterText(find.byType(TextField), 'Viagem');
    await tester.pump();
    expect(button(tester, 'Usar este nome'), isNull);
    await tester.enterText(find.byType(TextField), 'Camera');
    await tester.pump();
    await tap(tester, 'Usar este nome');
    expect(picked, (path: 'Fotos/Camera', isNew: true));
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('refuses a folder already synced, or around one', (tester) async {
    await open(tester);
    await tap(tester, 'Testes');
    expect(button(tester, 'Usar "Testes"'), isNull);
    expect(button(tester, 'Nova pasta aqui'), isNotNull);
    await tap(tester, 'Album');
    expect(button(tester, 'Usar "Album"'), isNull);
    expect(button(tester, 'Nova pasta aqui'), isNull);
    // Back goes up a level, not out.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Usar "Testes"'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
  });
}
