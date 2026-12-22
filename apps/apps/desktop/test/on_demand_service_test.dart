// The service over several passes, with a stand-in engine: what one pass
// records is what the next one takes for a deletion by the person.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:fbsync_desktop/src/sync/on_demand_service.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_sync_engine/lv_sync_engine.dart';

class _Engine extends SyncthingLocalEngine {
  _Engine(this.root) : super(binaryPath: '', homeDir: '');

  final String root;
  Map<String, GlobalFile> global = {};
  bool down = false;

  /// Runs as the rules are written, between the check and the deletion.
  void Function()? onRules;

  @override
  Future<Map<String, String>> folderPaths() async => {'f': root};
  @override
  Future<Map<String, GlobalFile>> globalFiles(String folderId) async => {
    ...global,
  };
  @override
  Future<void> setLocalIgnores(String folderId, List<String> patterns) async {
    if (down) throw SyncthingEngineException('down');
    onRules?.call();
  }

  @override
  Future<bool> isIgnoredHere(String folderId, String path) async => true;
  @override
  Future<bool> isSafelyOnServer(
    String folderId,
    String path, {
    required String serverDeviceId,
  }) async => true;
}

void main() {
  late Directory tmp;
  late _Engine engine;
  late List<String> calls;
  late int status;

  OnDemandService open() => OnDemandService(
    engine: engine,
    stateDir: '${tmp.path}/state',
    serverDeviceId: 'S',
    serverFolders: () async => {
      'f': (
        files: FilesApi(
          LvApiClient(
            baseUrl: 'http://x',
            httpClient: MockClient((r) async {
              calls.add('${r.method} ${r.url.path}');
              return http.Response('', status);
            }),
          ),
        ),
        path: 'p',
      ),
    },
  );

  GlobalFile g(int size) =>
      GlobalFile(size: size, modified: DateTime(2026, 10, 1));
  File at(String p) => File('${engine.root}/$p');

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('on_demand_service_');
    engine = _Engine('${tmp.path}/f');
    Directory('${engine.root}/.stfolder').createSync(recursive: true);
    calls = [];
    status = 204;
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('a placeholder that could not be written is not one the person '
      'deleted', () async {
    final service = open();
    // "x" is a file here, so nothing can be made inside it on any system.
    at('x').writeAsStringSync('arquivo');
    await service.enable('f');
    engine.global = {'x/y.txt': g(1), 'a:b?.txt': g(1), 'ok.txt': g(1)};
    for (var i = 0; i < 3; i++) {
      await service.reconcile('f');
    }
    expect(calls, isEmpty);
    expect(at('ok.txt.fbsync').existsSync(), isTrue);
    if (Platform.isWindows) expect(at('a').existsSync(), isFalse);

    // One that was there and is gone still is.
    at('ok.txt.fbsync').deleteSync();
    await service.reconcile('f');
    expect(calls, ['DELETE /api/resources/p/ok.txt']);
  });

  test('turning it off, cut short: nothing is deleted on the server', () async {
    final service = open();
    await service.enable('f');
    engine.global = {'a.txt': g(1), 'b.txt': g(1)};
    await service.reconcile('f');
    engine.down = true;
    await expectLater(service.disable('f'), throwsA(anything));
    expect(at('a.txt.fbsync').existsSync(), isFalse);

    engine.down = false;
    await open().reconcile('f');
    expect(calls, isEmpty);
    expect(at('a.txt.fbsync').existsSync(), isTrue);
  });

  test('freeing space keeps a file saved in the meantime', () async {
    final service = open();
    for (final n in ['a.txt', 'b.txt']) {
      at(n)
        ..writeAsStringSync('12345')
        ..setLastModifiedSync(DateTime(2026, 10, 1));
    }
    await service.enable('f');
    engine.global = {'a.txt': g(5), 'b.txt': g(5)};
    await service.reconcile('f');
    engine.onRules = () => at('a.txt').writeAsStringSync('salvo agora');
    await expectLater(
      service.freeSpace('f', 'a.txt'),
      throwsA(isA<NotOnServerYet>()),
    );
    expect(at('a.txt').readAsStringSync(), 'salvo agora');
    engine.onRules = null;
    expect(await service.freeSpace('f', 'b.txt'), 5);
    expect(at('b.txt').existsSync(), isFalse);
    expect(at('b.txt.fbsync').existsSync(), isTrue);
  });

  // The folder renamed on the web while a pass still has its former path: the
  // file was not deleted there, so it must not look deleted here for good.
  test('a deletion answered 503 (former path): the placeholder comes back on '
      'the next pass', () async {
    final service = open();
    await service.enable('f');
    engine.global = {'a.txt': g(1), 'b.txt': g(1)};
    await service.reconcile('f');
    status = 503;
    at('a.txt.fbsync').deleteSync();
    await service.reconcile('f');
    await service.reconcile('f');
    // Not tried again: the person sees it back and can delete it again.
    expect(calls, ['DELETE /api/resources/p/a.txt']);
    expect(at('a.txt.fbsync').existsSync(), isTrue);
    expect(at('b.txt.fbsync').existsSync(), isTrue);
  });

  test('a deletion answered 404 (former path): the file is not forgotten, its '
      'placeholder is back once the 2 min of grace are over', () async {
    final service = open();
    await service.enable('f');
    engine.global = {'a.txt': g(1)};
    await service.reconcile('f');
    status = 404;
    at('a.txt.fbsync').deleteSync();
    await service.reconcile('f');
    await service.reconcile('f');
    expect(calls, ['DELETE /api/resources/p/a.txt']);
    expect(at('a.txt.fbsync').existsSync(), isFalse);

    // The grace is only in memory: the app opened again stands in for it.
    await open().reconcile('f');
    expect(at('a.txt.fbsync').existsSync(), isTrue);
    expect(calls, hasLength(1));
  });
}
