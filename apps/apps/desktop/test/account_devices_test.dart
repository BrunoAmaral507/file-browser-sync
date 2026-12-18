import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/screens/account_screen.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'support/l10n.dart';

class _LoggedIn extends SessionNotifier {
  _LoggedIn(String baseUrl) : super() {
    state = SessionState(
      client: LvApiClient(baseUrl: baseUrl),
      username: 'u',
    );
  }
}

/// Serves the devices list; everything else the screen asks for answers 404,
/// which it treats as optional context.
Future<HttpServer> _server(List<Map<String, dynamic>> devices) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    if (req.uri.path == '/api/sync/devices') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(devices));
    } else {
      req.response.statusCode = 404;
    }
    await req.response.close();
  });
  return server;
}

Map<String, dynamic> _device(String id, String name, String pairedAt) => {
  'id': id,
  'ownerUserId': 1,
  'name': name,
  'platform': 'linux',
  'pairedAt': pairedAt,
};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The screen reads preferences, which go through path_provider: no
  // implementation in a plain `flutter test`, so point it at a temp dir.
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('account_devices_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => dir.path,
        );
  });

  // The application id rename made this computer pair a second time, under a
  // new Syncthing identity and the same hostname. Both rows used to read
  // "(este computador)", which is what sent the user looking for which was
  // which. With no kept link id to tell them apart, neither claims it — and
  // the pairing date, now on every row, is what does.
  testWidgets('two devices share this hostname: neither claims to be us', (
    tester,
  ) async {
    HttpOverrides.global = null;
    PackageInfo.setMockInitialValues(
      appName: 'x',
      packageName: 'x',
      version: '9.8.7',
      buildNumber: '1',
      buildSignature: '',
    );
    // Wide enough for the account rows: the default 800x600 surface
    // overflows on content this screen already had.
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final host = Platform.localHostname;
    final server = await tester.runAsync(
      () => _server([
        _device('velho', host, '2026-10-20T10:00:00Z'),
        _device('novo', host, '2026-10-27T10:00:00Z'),
      ]),
    );
    addTearDown(() => server!.close(force: true));

    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          (ref) => _LoggedIn('http://127.0.0.1:${server!.port}'),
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
          home: const AccountScreen(),
        ),
      ),
    );
    await _settle(tester);

    // The exact row label, not textContaining: the section title
    // ("Sincronização neste computador") carries those words too.
    expect(find.text('$host (este computador)'), findsNothing);
    expect(find.text(host), findsNWidgets(2));
    expect(find.textContaining('Pareado em'), findsNWidgets(2));
    // Which version is running, for "is the update in?" (2026-12-02).
    expect(find.text('Versão do app'), findsOneWidget);
    expect(find.text('9.8.7'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20)); // the client's timeouts
  });
}
