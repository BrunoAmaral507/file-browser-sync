import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/screens/sync_folders_screen.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_sync_engine/lv_sync_engine.dart';

import 'support/l10n.dart';

/// The screen's one real decision is local: which of the account's folders
/// this computer actually syncs ([folderIsHere], over the local engine's
/// folderPaths). Everything the user can do splits on it, and the two
/// defects this file guards both came from an action crossing that line —
/// so the engine is faked and only that map is set.
class _FakeEngine extends SyncthingLocalEngine {
  _FakeEngine(this.paths) : super(binaryPath: 'none', homeDir: '.');

  final Map<String, String> paths;

  @override
  Future<Map<String, String>> folderPaths() async => paths;
}

class _FakeCoordinator extends SyncCoordinator {
  _FakeCoordinator(this._engine, LvApiClient client)
    : super(
        syncApi: SyncApi(client),
        syncthingBinaryPath: 'none',
        homeDir: '.',
      );

  final SyncthingLocalEngine _engine;

  @override
  SyncthingLocalEngine get engine => _engine;

  // No local Syncthing to start, and no event feed: every other engine
  // call the screen makes is already best-effort inside a try.
  @override
  Future<void> ensureReady() async {}

  @override
  Stream<LvSyncEvent> watchEvents() => const Stream.empty();
}

class _LoggedIn extends SessionNotifier {
  _LoggedIn(LvApiClient client, SyncCoordinator coordinator) : super() {
    state = SessionState(
      client: client,
      username: 'u',
      syncCoordinator: coordinator,
    );
  }
}

Map<String, dynamic> _folder(String id, String name, String path) => {
  'id': id,
  'ownerUserId': 1,
  'stFolderId': 'st-$id',
  'label': name,
  'path': path,
  'mode': 'enviar-e-receber',
  'paused': false,
  'createdAt': DateTime.now().toUtc().toIso8601String(),
};

/// Two folders in the account. Everything else 404s: devices, status,
/// conflicts and the tree are context the screen does without.
Future<HttpServer> _server({String Function()? docsPath}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    if (req.uri.path == '/api/sync/folders') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode([
          _folder('aqui', 'Documentos', docsPath?.call() ?? 'docs'),
          _folder('la', 'Fotos', 'fotos'),
        ]),
      );
    } else {
      req.response.statusCode = 404;
    }
    await req.response.close();
  });
  return server;
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  required Map<String, String> here,
  required HttpServer server,
}) async {
  final client = LvApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
  final container = ProviderContainer(
    overrides: [
      sessionProvider.overrideWith(
        (ref) => _LoggedIn(client, _FakeCoordinator(_FakeEngine(here), client)),
      ),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        locale: testLocalePt,
        home: const Scaffold(body: SyncFoldersScreen()),
      ),
    ),
  );
  // Real sockets only make progress inside runAsync: the list, then
  // folderPaths, then the rebuild that splits the two.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

/// Lets the screen's own delayed work (a 10 s device re-read, the client's
/// timeouts) run out before teardown asks whether a timer is pending.
Future<void> _settle(WidgetTester tester) =>
    tester.pump(const Duration(seconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The account's folders split in two, and a folder is in exactly one
  // half — never both, never neither.
  testWidgets('a folder of the account that is not here is listed as such', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(_server);
    addTearDown(() => server!.close());

    await _pumpScreen(
      tester,
      here: {'st-aqui': '/casa/Documentos'},
      server: server!,
    );

    // "Documentos" is a card of its own; "Fotos" is only in the section.
    expect(find.text('Documentos'), findsOneWidget);
    expect(find.text('Na sua conta, em outros aparelhos'), findsOneWidget);
    expect(find.text('Fotos'), findsNothing);

    await tester.tap(find.text('Na sua conta, em outros aparelhos'));
    await tester.pump();

    expect(find.text('Fotos'), findsOneWidget);
    expect(find.text('Sincronizar neste computador'), findsOneWidget);
    // Still one card, not two: the halves do not overlap.
    expect(find.text('Documentos'), findsOneWidget);
    await _settle(tester);
  });

  // The regression: pausing is SERVER-side, so a "pause everything" on a
  // computer that syncs nothing would stop the folders of the phone that
  // does. The control is not offered when there is nothing here to pause.
  testWidgets('with nothing synced here there is nothing to pause', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(_server);
    addTearDown(() => server!.close());

    await _pumpScreen(tester, here: const {}, server: server!);

    expect(
      find.widgetWithIcon(IconButton, Icons.pause_circle_outline),
      findsNothing,
    );
    expect(
      find.text('Nenhuma pasta sincronizada neste computador ainda.'),
      findsOneWidget,
    );
    // Both folders fell to the other half, folded like everywhere else.
    expect(find.text('Sincronizar neste computador'), findsNothing);
    await tester.tap(find.text('Na sua conta, em outros aparelhos'));
    await tester.pump();
    expect(find.text('Sincronizar neste computador'), findsNWidgets(2));
    await _settle(tester);
  });

  testWidgets('a folder synced here can be paused', (tester) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(_server);
    addTearDown(() => server!.close());

    await _pumpScreen(
      tester,
      here: {'st-aqui': '/casa/Documentos'},
      server: server!,
    );

    expect(
      find.widgetWithIcon(IconButton, Icons.pause_circle_outline),
      findsOneWidget,
    );
    await _settle(tester);
  });

  // Renamed on the web with this screen open: the card kept the old address
  // until someone pressed refresh.
  testWidgets('a folder renamed on the web shows its new address by itself', (
    tester,
  ) async {
    HttpOverrides.global = null;
    var path = 'docs';
    final server = (await tester.runAsync(
      () => _server(docsPath: () => path),
    ))!;
    addTearDown(() => server.close(force: true));
    await _pumpScreen(tester, here: {'st-aqui': '/tmp/docs'}, server: server);
    expect(find.textContaining('docs-novo', findRichText: true), findsNothing);

    path = 'docs-novo';
    await tester.pump(const Duration(minutes: 1));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(
      find.textContaining('docs-novo', findRichText: true),
      findsOneWidget,
    );
    await _settle(tester);
  });

  // The defect that reached the phone: the menu offered one "remove",
  // which left the account. Stopping here and leaving the account are two
  // different sentences, and both have to be on the menu.
  testWidgets('the menu separates stopping here from leaving the account', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(_server);
    addTearDown(() => server!.close());

    await _pumpScreen(
      tester,
      here: {'st-aqui': '/casa/Documentos'},
      server: server!,
    );

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();

    expect(find.text('Parar de sincronizar neste computador'), findsOneWidget);
    expect(find.text('Remover a pasta da sincronização'), findsOneWidget);
    await _settle(tester);
  });

  // Folded by default, whether or not there are folders here.
  testWidgets('the other-devices section folds away', (tester) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(_server);
    addTearDown(() => server!.close());

    await _pumpScreen(
      tester,
      here: {'st-aqui': '/casa/Documentos'},
      server: server!,
    );

    // The folder cards have chevrons of their own: only the header's.
    Finder chevron(IconData icon) => find.descendant(
      of: find.ancestor(
        of: find.text('Na sua conta, em outros aparelhos'),
        matching: find.byType(InkWell),
      ),
      matching: find.byIcon(icon),
    );

    // Something is here, so it starts closed.
    expect(find.text('Sincronizar neste computador'), findsNothing);
    expect(chevron(Icons.expand_more), findsOneWidget);

    await tester.tap(find.text('Na sua conta, em outros aparelhos'));
    await tester.pump();

    expect(find.text('Sincronizar neste computador'), findsOneWidget);
    expect(chevron(Icons.expand_less), findsOneWidget);
    await _settle(tester);
  });
}
