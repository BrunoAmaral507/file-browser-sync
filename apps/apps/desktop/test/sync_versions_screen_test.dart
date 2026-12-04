import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/screens/sync_versions_screen.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(String baseUrl) : super() {
    state = SessionState(
      client: LvApiClient(baseUrl: baseUrl),
      username: 'u',
    );
  }
}

/// A local stand-in for the versions endpoint (tree and retention answer
/// 404: the screen treats them as optional context).
Future<HttpServer> _server({bool empty = false}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final now = DateTime.now().toUtc().toIso8601String();
  Map<String, dynamic> v() => {'versionTime': now, 'modTime': now, 'size': 10};
  server.listen((req) async {
    if (req.uri.path == '/api/sync/folders/f/versions') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode(
          empty
              ? <String, dynamic>{}
              : {
                  'docs/nota.txt': [v()],
                  'docs/outra.txt': [v()],
                },
        ),
      );
    } else {
      req.response.statusCode = 404;
    }
    await req.response.close();
  });
  return server;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // From a file's "Versões anteriores" in the tree: the list opens filtered
  // to that file, with the search box saying so (and clearable).
  testWidgets('opens filtered to the file it was opened for', (tester) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(_server);
    addTearDown(() => server!.close());

    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _LoggedIn('http://127.0.0.1:${server!.port}'),
        ),
      ],
    );
    addTearDown(container.dispose);
    final folder = LvSyncFolder(
      id: 'f',
      ownerUserId: 1,
      stFolderId: 'st',
      label: 'Docs',
      path: 'docs',
      mode: LvSyncMode.values.first,
      paused: false,
      createdAt: DateTime.now(),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          locale: testLocalePt,
          home: Scaffold(
            body: SyncVersionsScreen(
              folder: folder,
              initialQuery: 'docs/nota.txt',
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    expect(find.widgetWithText(TextField, 'docs/nota.txt'), findsOneWidget);
    expect(find.textContaining('outra.txt'), findsNothing);
    expect(find.textContaining('nota.txt'), findsWidgets);
    await tester.pump(const Duration(seconds: 20)); // the client's timeouts
  });

  // Opened for a file in a folder with no versions at all: the message
  // answers about the file, not "nothing in this folder".
  testWidgets('a file with no versions is told about that file', (
    tester,
  ) async {
    HttpOverrides.global = null;
    final server = await tester.runAsync(() => _server(empty: true));
    addTearDown(() => server!.close());

    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _LoggedIn('http://127.0.0.1:${server!.port}'),
        ),
      ],
    );
    addTearDown(container.dispose);
    final folder = LvSyncFolder(
      id: 'f',
      ownerUserId: 1,
      stFolderId: 'st',
      label: 'Docs',
      path: 'docs',
      mode: LvSyncMode.values.first,
      paused: false,
      createdAt: DateTime.now(),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          locale: testLocalePt,
          home: Scaffold(
            body: SyncVersionsScreen(
              folder: folder,
              initialQuery: 'docs/nota.txt',
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }

    expect(
      find.textContaining('Este arquivo ainda não tem versões'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 20)); // the client's timeouts
  });
}
