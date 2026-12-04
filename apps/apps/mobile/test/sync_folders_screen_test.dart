import 'dart:convert';
import 'dart:io';

import 'package:fbsync_mobile/src/screens/sync_folders_screen.dart';
import 'package:fbsync_mobile/src/session/session_provider.dart';
import 'package:fbsync_mobile/src/sync/sync_coordinator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/folders.dart';
import 'support/l10n.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(String baseUrl, String stateFile) {
    final client = LvApiClient(baseUrl: baseUrl);
    state = SessionState(
      client: client,
      username: 'maria',
      syncCoordinator: SyncCoordinator(
        syncApi: SyncApi(client),
        client: client,
        stateFilePath: stateFile,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<FakeServer> realServer(
    WidgetTester tester,
    List<Map<String, dynamic>> folders,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(() => FakeServer.start(folders));
    addTearDown(() => server!.close());
    return server!;
  }

  Future<String> stateFile(
    WidgetTester tester,
    Map<String, String> localPaths,
  ) async {
    final path = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('fbsync-sync-test');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/sync_state.json');
      await file.writeAsString(
        jsonEncode({
          for (final e in localPaths.entries) e.key: {'localPath': e.value},
        }),
      );
      return file.path;
    });
    return path!;
  }

  /// Ver files_screen_test: pumpAndSettle travaria nos spinners.
  Future<void> settle(WidgetTester tester, {int rounds = 20}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    required FakeServer server,
    required String stateFilePath,
  }) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _LoggedIn(server.baseUrl, stateFilePath),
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
          home: const SyncFoldersScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('lists only what is NOT on this phone, shared folders too', (
    tester,
  ) async {
    final server = await realServer(tester, [
      folderJson('aqui', label: 'fotos'),
      folderJson('la', label: 'abc', path: '/Documentos/abc'),
      folderJson('alheia', label: 'Viagem', access: 'read', ownerName: 'joao'),
    ]);
    final path = await stateFile(tester, {'aqui': '/storage/emulated/0/DCIM'});
    await pump(tester, server: server, stateFilePath: path);

    // A que está neste celular pertence a Arquivos, não a esta tela.
    expect(find.text('fotos'), findsNothing);
    expect(find.text('abc'), findsOneWidget);
    // Antes, uma pasta compartilhada sem cópia aqui ficava escondida — e
    // não havia como sincronizá-la nunca.
    expect(find.text('Viagem'), findsOneWidget);
    // Onde ela está no servidor.
    expect(find.textContaining('/Documentos/abc'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('each one offers to come to this phone, and names no other', (
    tester,
  ) async {
    final server = await realServer(tester, [folderJson('la', label: 'abc')]);
    final path = await stateFile(tester, {});
    await pump(tester, server: server, stateFilePath: path);

    expect(find.text('Sincronizar neste celular'), findsOneWidget);
    // O servidor não sabe em que aparelho a pasta está; o texto não finge
    // saber (ver o doc da tela).
    expect(find.text('Na sua conta, não neste celular'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('with everything already here it says so', (tester) async {
    final server = await realServer(tester, [
      folderJson('aqui', label: 'fotos'),
    ]);
    final path = await stateFile(tester, {'aqui': '/storage/emulated/0/DCIM'});
    await pump(tester, server: server, stateFilePath: path);

    expect(
      find.text('Tudo o que está na sua conta já está neste celular.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 20));
  });
}
