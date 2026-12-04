// O envio de 1 GB de 2026-12-01: recomeçava do zero, rodava duas vezes ao
// mesmo tempo e deixava todas as pastas com erro quando a rede caía.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:fbsync_mobile/src/screens/folders_shared.dart';
import 'package:fbsync_mobile/src/sync/pass_lock.dart';
import 'package:fbsync_mobile/src/sync/sync_activity.dart';
import 'package:fbsync_mobile/src/sync/sync_coordinator.dart';
import 'package:fbsync_mobile/src/sync/transfer_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/folders.dart';
import 'support/l10n.dart';

/// A server good enough for a pass, whose network can be cut.
class _Server {
  late HttpServer http;
  bool down = false;

  /// Goes down right after this many pieces.
  int patchesLeft = -1;

  /// Cuts on this path only.
  String? cutOn;

  /// Holds each piece's answer this long, as a slow network.
  Duration patchDelay = Duration.zero;

  /// Called as each piece arrives.
  void Function()? onPatch;

  /// Answers this path with 500, as a server in trouble.
  String? breakOn;
  final files = <String, (int, DateTime)>{};
  final log = <String>[];
  final stored = <String, (String, int, int)>{};

  Future<void> start() async {
    http = await HttpServer.bind('127.0.0.1', 0);
    http.listen((r) async {
      final path = Uri.decodeComponent(r.uri.path);
      log.add('${r.method} $path');
      var body = 0;
      await for (final p in r) {
        body += p.length;
      }
      final res = r.response;
      if (down || cutOn != null && path.contains(cutOn!)) {
        final socket = await res.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      if (breakOn != null && path.contains(breakOn!)) {
        res.statusCode = 500;
        await res.close();
        return;
      }
      res.headers.contentType = ContentType.json;
      if (path.startsWith('/api/tus/')) {
        final name = path.substring('/api/tus'.length);
        switch (r.method) {
          case 'POST':
            stored[name] = (
              r.headers.value('upload-key')!,
              int.parse(r.headers.value('upload-length')!),
              0,
            );
            res.statusCode = 201;
          case 'HEAD':
            final s = stored[name];
            res.statusCode = s == null ? 404 : 200;
            if (s != null) {
              res.headers
                ..set('upload-key', s.$1)
                ..set('upload-offset', '${s.$3}');
            }
          case 'PATCH':
            onPatch?.call();
            await Future<void>.delayed(patchDelay);
            final s = stored[name]!;
            final at = s.$3 + body;
            if (--patchesLeft == 0) down = true;
            res.headers.set('upload-offset', '$at');
            res.statusCode = 204;
            if (at == s.$2) {
              stored.remove(name);
              files[name] = (at, DateTime.utc(2030));
            } else {
              stored[name] = (s.$1, s.$2, at);
            }
        }
      } else if (path == '/api/sync/folders') {
        res.write(jsonEncode([folderJson('a', label: 'a')..['path'] = 'a']));
      } else if (path.contains('/ignores')) {
        res.write(jsonEncode({'patterns': <String>[], 'lines': <String>[]}));
      } else if (r.method == 'POST') {
        files[path.substring('/api/resources'.length)] = (
          body,
          DateTime.utc(2030),
        );
      } else {
        final at = path.substring('/api/resources'.length);
        final one = files[at];
        res.write(
          jsonEncode({
            'name': at.split('/').last,
            'path': at,
            'size': one?.$1 ?? 0,
            'isDir': one == null,
            'modified': (one?.$2 ?? DateTime.utc(2030)).toIso8601String(),
            'items': [
              for (final f in files.entries)
                if (one == null && File(f.key).parent.path == at)
                  {
                    'name': f.key.split('/').last,
                    'path': f.key,
                    'size': f.value.$1,
                    'isDir': false,
                    'modified': f.value.$2.toIso8601String(),
                  },
            ],
          }),
        );
      }
      await res.close();
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  const chunk = FilesApi.uploadChunk;
  late _Server server;
  late Directory dir;

  SyncCoordinator coordinator() {
    final client = LvApiClient(baseUrl: 'http://127.0.0.1:${server.http.port}');
    return SyncCoordinator(
      syncApi: SyncApi(client),
      client: client,
      stateFilePath: '${dir.path}/sync_state.json',
    );
  }

  LvSyncFolder folder(String id) =>
      LvSyncFolder.fromJson(folderJson(id, label: id)..['path'] = id);

  Future<File> link(SyncCoordinator c, String id, String name, int size) async {
    final local = await Directory('${dir.path}/$id').create();
    await c.linkLocalFolder(id, local.path);
    return File('${local.path}/$name')..writeAsBytesSync(List.filled(size, 7));
  }

  setUp(() async {
    HttpOverrides.global = null;
    FilesApi.uploadRetries = List.filled(2, Duration.zero);
    server = _Server();
    await server.start();
    dir = await Directory.systemTemp.createTemp('fbsync-big-');
  });
  tearDown(() async {
    await server.http.close(force: true);
    await dir.delete(recursive: true);
  });

  test('a rede cai no meio: nada vira erro, e a próxima continua', () async {
    final c = coordinator();
    await link(c, 'a', 'grande.bin', 3 * chunk);
    await link(c, 'b', 'x.txt', 3);
    server.patchesLeft = 1;
    final results = await c.syncAll([folder('a'), folder('b')]);
    expect(results.keys, ['a']);
    expect(results['a']!.offline, isTrue);
    expect(results['a']!.failed, 0);
    final states = await c.loadStates();
    expect(states['a']!.waitingConnection, isTrue);
    expect(states['a']!.lastSyncFailed, isFalse);
    expect(states['a']!.lastSyncAt, isNull);
    expect(states['b']!.waitingConnection, isFalse, reason: 'nem foi tentada');
    expect(c.activity.value, isEmpty);
    final (_, _, reached) = server.stored['/a/grande.bin']!;
    expect(reached, greaterThanOrEqualTo(chunk));

    // Outra execução do app: só o arquivo de estado sobrevive.
    server.down = false;
    server.log.clear();
    final again = coordinator();
    await again.syncAll([folder('a'), folder('b')]);
    expect(server.log, isNot(contains('POST /api/tus/a/grande.bin')));
    expect(server.files['/a/grande.bin']!.$1, 3 * chunk);
    final after = await again.loadStates();
    expect(after['a']!.waitingConnection, isFalse);
    expect(after['a']!.lastSyncFailed, isFalse);

    server.log.clear();
    await again.syncAll([folder('a')]);
    expect(server.log.where((l) => l.contains('tus') || l.contains('raw')), []);
  });

  test('editado entre as tentativas: não junta as duas versões', () async {
    final c = coordinator();
    final f = await link(c, 'a', 'grande.bin', 2 * chunk);
    server.patchesLeft = 1;
    await c.syncAll([folder('a')]);
    server.down = false;
    server.log.clear();
    f.writeAsBytesSync(List.filled(2 * chunk, 9));
    f.setLastModifiedSync(DateTime(2031));
    await coordinator().syncAll([folder('a')]);
    expect(server.log, contains('POST /api/tus/a/grande.bin'));
  });

  // On the phone it was a delete; Windows (where tests run) cannot delete
  // an open file, and a change takes the same path (size or time differs).
  test('apagado ou mudado no meio do envio: para logo, sem erro', () async {
    final c = coordinator();
    final f = await link(c, 'a', 'grande.bin', 6 * chunk);
    server.patchDelay = const Duration(milliseconds: 700);
    server.onPatch = () => f.setLastModifiedSync(DateTime(2031));
    final s = (await c.syncAll([folder('a')]))['a']!;
    expect((s.failed, s.failureReason, s.offline), (0, null, false));
    expect(
      server.log.where((l) => l.startsWith('PATCH')).length,
      lessThan(4),
      reason: 'parou em vez de ir até o fim',
    );
    expect(server.files, isNot(contains('/a/grande.bin')));
    final state = (await c.loadStates())['a']!;
    expect(state.lastSyncFailed, isFalse);
    expect(state.lastLocal, isNot(contains('grande.bin')));
  });

  test('sobra escondida de cópia cortada: apagada depois de 1 h', () async {
    final c = coordinator();
    final local = await Directory('${dir.path}/a/Sub').create(recursive: true);
    await c.linkLocalFolder('a', '${dir.path}/a');
    final old = File('${local.path}/.velho.7z.fbsync-part')
      ..writeAsBytesSync([1])
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 2)));
    final fresh = File('${local.path}/.novo.7z.fbsync-part')
      ..writeAsBytesSync([1]);
    final s = (await c.syncAll([folder('a')]))['a']!;
    expect(s.failed, 0, reason: s.failureReason);
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue, reason: 'pode estar sendo gravada');
    expect(server.log.where((l) => l.contains('fbsync-part')), isEmpty);
  });

  test('a rede cai no segundo arquivo: o primeiro não vira conflito', () async {
    final c = coordinator();
    await link(c, 'a', 'a.bin', chunk + 1);
    File('${dir.path}/a/b.bin').writeAsBytesSync(List.filled(chunk + 1, 1));
    server.cutOn = '/tus/a/b.bin';
    expect((await c.syncAll([folder('a')]))['a']!.offline, isTrue);
    server.cutOn = null;
    server.log.clear();
    final s = (await coordinator().syncAll([folder('a')]))['a']!;
    expect((s.uploaded, s.downloaded, s.conflicts), (1, 0, 0));
  });

  test(
    'app encerrado no segundo arquivo: o primeiro já estava anotado',
    () async {
      final c = coordinator();
      await link(c, 'a', 'a.bin', chunk + 1);
      File('${dir.path}/a/b.bin').writeAsBytesSync(List.filled(chunk + 1, 1));
      Map<String, dynamic>? atB;
      c.activity.addListener(() {
        if (c.activity.value['a']?.file == 'b.bin') {
          atB ??= jsonDecode(
            File('${dir.path}/sync_state.json').readAsStringSync(),
          ) as Map<String, dynamic>;
        }
      });
      await c.syncAll([folder('a')]);
      expect((atB!['a'] as Map)['lastRemote'], contains('a.bin'));
    },
  );

  test('recusa do servidor é erro só da pasta dela', () async {
    final c = coordinator();
    await link(c, 'a', 'x.txt', 3);
    await link(c, 'b', 'y.txt', 3);
    server.breakOn = '/api/resources/a/x.txt';
    final results = await c.syncAll([folder('a'), folder('b')]);
    expect(results['a']!.failed, 1);
    expect(results['b']!.failed, 0);
    final states = await c.loadStates();
    expect(states['a']!.lastSyncFailed, isTrue);
    expect(states['b']!.lastSyncFailed, isFalse);
    expect(server.files.keys, contains('/b/y.txt'));
  });

  test('pedida de novo enquanto espera a vez, é a mesma passada', () async {
    final c = coordinator();
    await link(c, 'a', 'x.txt', 3);
    await link(c, 'b', 'y.txt', 3);
    final first = c.syncFolder(folder('a'));
    final waiting = c.syncFolder(folder('b'));
    expect(c.activity.value['b']!.queued, isTrue);
    expect(identical(c.syncFolder(folder('b')), waiting), isTrue);
    await Future.wait([first, waiting]);
    expect(c.activity.value, isEmpty);
  });

  group('trava', () {
    test('só um por vez, e volta a ficar livre', () async {
      final a = (await PassLock.tryAcquire())!;
      expect(await PassLock.tryAcquire(), isNull);
      a.release();
      final b = (await PassLock.tryAcquire())!;
      b.release();
    });

    test('em outro isolate também vale', () async {
      final out = ReceivePort();
      final iso = await Isolate.spawn(_hold, out.sendPort);
      expect(await out.first, isTrue);
      expect(await PassLock.tryAcquire(), isNull);
      iso.kill(priority: Isolate.immediate);
      // Morreu sem soltar: quem vem depois toma.
      final lock = await PassLock.tryAcquire(
        timeout: const Duration(milliseconds: 500),
      );
      expect(lock, isNotNull);
      lock!.release();
    });

    test('o pedido de vez chega ao segundo plano em outro isolate', () async {
      final out = ReceivePort();
      final iso = await Isolate.spawn(_holdUntilAsked, out.sendPort);
      final said = StreamIterator(out);
      expect(await said.moveNext() && said.current == 'segurando', isTrue);
      PassLock.askToYield();
      expect(await said.moveNext() && said.current == 'pediram', isTrue);
      iso.kill(priority: Isolate.immediate);
      out.close();
      IsolateNameServer.removePortNameMapping(PassLock.name);
    });

    test('a passada do app espera a do segundo plano', () async {
      final c = coordinator();
      await link(c, 'a', 'x.txt', 3);
      final background = (await PassLock.tryAcquire())!;
      final pass = c.syncFolder(folder('a'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(server.log, isEmpty);
      background.release();
      await pass;
      expect(server.files.keys, contains('/a/x.txt'));
    });
  });

  test('o app na frente toma a vez: o segundo plano para e o app continua o mesmo envio', () async {
    final lock = (await PassLock.tryAcquire())!;
    final client = LvApiClient(baseUrl: 'http://127.0.0.1:${server.http.port}');
    final background = SyncCoordinator(
      syncApi: SyncApi(client),
      client: client,
      stateFilePath: '${dir.path}/sync_state.json',
      lockHeld: true,
      shouldYield: () => lock.yieldAsked,
    )..activity.reportToApp();
    final app = coordinator()..activity.listenToBackground();
    await link(background, 'a', 'grande.bin', 4 * chunk);
    server.patchDelay = const Duration(milliseconds: 300);

    final behind = background.syncAll([folder('a')]).whenComplete(lock.release);
    // Already sending: the stop has to come between two pieces.
    while ((app.activity.remote['a']?.done ?? 0) == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await app.takeOverFromBackground();
    final results = await behind;

    expect(results['a']!.yielded, isTrue);
    expect(results['a']!.failed, 0);
    expect(server.files['/a/grande.bin']!.$1, 4 * chunk);
    expect(
      server.log.where((l) => l == 'POST /api/tus/a/grande.bin'),
      hasLength(1),
      reason: 'continuou o mesmo envio, não recomeçou',
    );
    final states = await app.loadStates();
    expect(states['a']!.waitingConnection, isFalse);
    expect(states['a']!.lastSyncFailed, isFalse);
    expect(app.activity.value, isEmpty);
    app.activity.stopListening();
  });

  testWidgets('dentro da pasta aparece o que ela está enviando', (t) async {
    final activity = SyncActivity();
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        locale: testLocalePt,
        home: Scaffold(
          body: FolderActivityBar(activity: activity, folderId: 'a'),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    activity.set('a', const FolderActivity(copying: true));
    await t.pump();
    expect(find.text('Copiando para a pasta…'), findsOneWidget);
    activity.set(
      'a',
      const FolderActivity(file: 'v.mp4', done: 5, total: 10, speed: 3),
    );
    await t.pump();
    expect(find.textContaining('v.mp4'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    activity.set('b', const FolderActivity(queued: true));
    activity.set('a', null);
    await t.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  test('o app mostra o que o segundo plano envia', () async {
    final app = SyncActivity()..listenToBackground();
    final worker = SyncActivity()..reportToApp();
    worker.set(
      'a',
      const FolderActivity(file: 'v.mp4', done: 5, total: 10, speed: 3),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(app.value['a']!.done, 5);
    expect(app.local, isEmpty);
    worker.set('a', null);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(app.value, isEmpty);
    app.stopListening();
  });

  test('velocidade: dos últimos segundos, e nunca negativa', () {
    var now = DateTime(2026);
    final out = <FolderActivity>[];
    final meter = TransferMeter(out.add, now: () => now);
    for (var i = 0; i <= 20; i++) {
      meter('f', true, i * 100, 10000);
      now = now.add(const Duration(milliseconds: 250));
    }
    expect(out.length, lessThan(13));
    expect(out.last.speed, 400);
    meter('f', true, 10, 10000);
    now = now.add(const Duration(seconds: 1));
    meter('f', true, 20, 10000);
    expect(out.last.speed, 10);
    meter('outro', false, 1, 5);
    expect((out.last.file, out.last.speed), ('outro', 0));
  });

  test('a notificação só aparece se demora, e some no fim', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(TransferService.channel, (c) async {
          calls.add(c.method);
          if (calls.length == 1) throw PlatformException(code: 'not-allowed');
          return null;
        });
    var now = DateTime(2026);
    final activity = SyncActivity();
    final service = TransferService(activity, now: () => now);
    void tick(int ms) {
      now = now.add(Duration(milliseconds: ms));
      activity.set('a', FolderActivity(file: 'v', done: ms, total: 9999));
    }

    tick(0);
    tick(1000);
    expect(calls, isEmpty);
    tick(1500);
    tick(200);
    expect(calls, ['show']);
    tick(1000);
    expect(calls, ['show', 'show']);
    activity.set('b', const FolderActivity(queued: true));
    activity.set('a', null);
    expect(calls, hasLength(2));
    activity.set('b', null);
    await Future<void>.delayed(Duration.zero);
    expect(calls.last, 'hide');
    service.stop();
  });

  test('o que terminou fica avisado na notificação', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(TransferService.channel, (c) async {
          calls.add(c);
          return null;
        });
    var now = DateTime(2026);
    final activity = SyncActivity();
    final service = TransferService(activity, now: () => now);
    activity.set('a', const FolderActivity(file: 'v.mp4', done: 1, total: 9));
    now = now.add(const Duration(seconds: 3));
    activity.set('a', const FolderActivity(file: 'v.mp4', done: 5, total: 9));
    activity.fileDone('v.mp4', true);
    activity.set('a', null);
    await Future<void>.delayed(Duration.zero);
    expect(calls.map((c) => c.method), ['show', 'done']);
    expect((calls.last.arguments as Map)['text'], contains('v.mp4'));

    // Cut short (nothing finished): just goes away.
    now = now.add(const Duration(seconds: 1));
    activity.set('a', const FolderActivity(file: 'w', done: 1, total: 9));
    now = now.add(const Duration(seconds: 3));
    activity.set('a', const FolderActivity(file: 'w', done: 2, total: 9));
    activity.set('a', null);
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.method, 'hide');
    service.stop();
  });
}

Future<void> _hold(SendPort out) async {
  final lock = await PassLock.tryAcquire();
  out.send(
    lock != null && IsolateNameServer.lookupPortByName(PassLock.name) != null,
  );
  await Completer<void>().future;
}

Future<void> _holdUntilAsked(SendPort out) async {
  final lock = (await PassLock.tryAcquire())!;
  out.send('segurando');
  while (!lock.yieldAsked) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  out.send('pediram');
  await Completer<void>().future;
}
