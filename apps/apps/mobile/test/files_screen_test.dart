import 'dart:convert';
import 'dart:io';

import 'package:fbsync_mobile/src/screens/files_screen.dart';
import 'package:fbsync_mobile/src/session/session_provider.dart';
import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/sync_activity.dart';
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
      syncCoordinator: _Coordinator(
        syncApi: SyncApi(client),
        client: client,
        stateFilePath: stateFile,
      ),
    );
  }
}

/// O endereço no servidor com que cada passada foi pedida.
final _asked = <String>[];

class _Coordinator extends SyncCoordinator {
  _Coordinator({
    required super.syncApi,
    required super.client,
    required super.stateFilePath,
  });

  @override
  Future<SyncSummary?> syncFolder(LvSyncFolder folder) async {
    _asked.add(folder.path);
    activity.set(folder.id, const FolderActivity());
    activity.set(folder.id, null);
    return const SyncSummary();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Fora do relógio falso: criado dentro do corpo do teste, o idleTimeout
  /// do HttpServer fica como timer pendente e derruba o teste no fim.
  Future<FakeServer> realServer(
    WidgetTester tester,
    List<Map<String, dynamic>> folders,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(() => FakeServer.start(folders));
    addTearDown(() => server!.close());
    return server!;
  }

  /// O arquivo de estado de verdade: é ele, e só ele, que diz o que está
  /// neste celular. Criado em runAsync — dentro do relógio falso do
  /// testWidgets, um Future de dart:io nunca completa.
  Future<String> stateFile(
    WidgetTester tester,
    Map<String, String> localPaths,
  ) async {
    final path = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('fbsync-files-test');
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

  /// Deixa o que é de verdade (HTTP no loopback, leitura do sync_state.json)
  /// andar fora do relógio falso, pumpando entre uma rodada e outra. Faz o
  /// papel do pumpAndSettle, que aqui travaria: a tela tem spinners
  /// indeterminados enquanto carrega.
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
          home: const FilesScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  /// Deixa vencer o keep-alive do cliente HTTP, senão ele fica como timer
  /// pendente e derruba o teste no fim (mesmo truque do trash_screen_test).
  Future<void> settleHttp(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 20));

  testWidgets('shows what each folder is doing', (tester) async {
    final server = await realServer(tester, [
      folderJson('a', label: 'fotos'),
      folderJson('b', label: 'docs'),
    ]);
    final path = await stateFile(tester, {'a': '/x/a', 'b': '/x/b'});
    await pump(tester, server: server, stateFilePath: path);
    final activity = ProviderScope.containerOf(
      tester.element(find.byType(FilesScreen)),
    ).read(sessionProvider).syncCoordinator!.activity;
    activity
      ..set(
        'a',
        const FolderActivity(
          file: 'v.mp4',
          done: 440401920,
          total: 1073741824,
          speed: 4194304,
        ),
      )
      ..set('b', const FolderActivity(queued: true));
    await tester.pump();
    expect(find.text('Enviando v.mp4'), findsOneWidget);
    expect(find.text('420,0 MB de 1,0 GB · 4,0 MB/s'), findsOneWidget);
    expect(find.text('Na fila'), findsOneWidget);
    // Only the one sending spins; the one waiting shows a clock.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.widgetWithIcon(IconButton, Icons.schedule), findsOneWidget);
    activity
      ..set('a', null)
      ..set('b', null);
    await settle(tester);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await settleHttp(tester);
  });

  testWidgets('a folder renamed on the web syncs at its new address', (
    tester,
  ) async {
    final folder = folderJson('a', label: 'fotos')..['path'] = '/Fotos';
    final server = await realServer(tester, [folder]);
    final path = await stateFile(tester, {'a': '/x/a'});
    await pump(tester, server: server, stateFilePath: path);
    _asked.clear();
    for (final now in ['/Album', '/Final']) {
      folder['path'] = now; // renamed while the list is on screen
      await tester.tap(find.byTooltip('Sincronizar tudo agora'));
      await settle(tester);
    }
    expect(_asked, ['/Album', '/Final']);
    await settleHttp(tester);
  });

  testWidgets('the card shows the server address and follows a rename', (
    tester,
  ) async {
    final folder = folderJson('a', label: 'fotos')..['path'] = '/Testes/Fotos';
    final server = await realServer(tester, [folder]);
    final path = await stateFile(tester, {'a': '/x/a'});
    await pump(tester, server: server, stateFilePath: path);
    expect(find.text('No servidor: Testes/Fotos'), findsOneWidget);

    folder['path'] = '/Testes/Album'; // renamed on the web, nothing touched
    await tester.pump(const Duration(minutes: 1));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await settle(tester);
    expect(find.text('No servidor: Testes/Album'), findsOneWidget);

    folder['path'] = '/Testes/Final'; // and on coming back to the app
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(tester);
    expect(find.text('No servidor: Testes/Final'), findsOneWidget);
    await settleHttp(tester);
  });

  testWidgets('lists only the folders this phone syncs', (tester) async {
    final server = await realServer(tester, [
      folderJson('aqui', label: 'fotos'),
      folderJson('la', label: 'abc'),
      folderJson('alheia', label: 'Viagem', access: 'read', ownerName: 'joao'),
    ]);
    final path = await stateFile(tester, {
      'aqui': '/storage/emulated/0/DCIM/Camera',
    });
    await pump(tester, server: server, stateFilePath: path);

    expect(find.text('fotos'), findsOneWidget);
    // As outras duas são da conta, não deste celular: elas vivem na
    // Sincronização, com o botão de trazer para cá.
    expect(find.text('abc'), findsNothing);
    expect(find.text('Viagem'), findsNothing);
    // Onde ela está no celular, e o modo.
    expect(find.textContaining('DCIM › Camera'), findsOneWidget);
    await settleHttp(tester);
  });

  testWidgets('with nothing here it says so', (tester) async {
    final server = await realServer(tester, [folderJson('la', label: 'abc')]);
    final path = await stateFile(tester, {});
    await pump(tester, server: server, stateFilePath: path);

    expect(find.textContaining('Nenhuma pasta sincronizada'), findsOneWidget);
    // The gallery backup is gone: this app syncs folders, nothing else.
    expect(find.text('Backup de fotos'), findsNothing);
    await settleHttp(tester);
  });

  testWidgets('the menu separates stopping here from leaving the account', (
    tester,
  ) async {
    final server = await realServer(tester, [
      folderJson('aqui', label: 'fotos'),
    ]);
    final path = await stateFile(tester, {
      'aqui': '/storage/emulated/0/Download',
    });
    await pump(tester, server: server, stateFilePath: path);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester, rounds: 6);

    expect(find.text('Pausar'), findsOneWidget);
    expect(find.text('Parar de sincronizar neste celular'), findsOneWidget);
    expect(find.text('Remover a pasta da sincronização'), findsOneWidget);
    await settleHttp(tester);
  });

  testWidgets('stopping here touches nothing on the server', (tester) async {
    final server = await realServer(tester, [
      folderJson('aqui', label: 'fotos'),
    ]);
    final path = await stateFile(tester, {
      'aqui': '/storage/emulated/0/Download',
    });
    await pump(tester, server: server, stateFilePath: path);

    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester);
    await tester.tap(find.text('Parar de sincronizar neste celular'));
    await settle(tester, rounds: 6);
    await tester.tap(find.text('Parar aqui'));
    // A gravação do sync_state.json é dart:io de verdade: precisa de mais
    // rodadas fora do relógio falso do que uma animação.
    await settle(tester);

    // O vínculo local, e só ele, desapareceu.
    final left = await tester.runAsync(() => File(path).readAsString());
    expect(jsonDecode(left!), isEmpty);
    // A regressão cara: isto nunca pode virar um DELETE da pasta.
    expect(
      server.requests.where((r) => r.startsWith('DELETE')),
      isEmpty,
      reason: server.requests.join(', '),
    );
    await settleHttp(tester);
  });
}
