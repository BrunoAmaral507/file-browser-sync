// Sync through the HTTPS tunnel, with a REAL Syncthing and the REAL backend,
// over a network that misbehaves on purpose. Skipped by default; run:
//   LV_OD_USER=<user> LV_OD_PASSWORD=<password> \
//     flutter test test/sync_tunnel_integration_test.dart --run-skipped
// FB_TUNNEL_PROXY=host:port sends the tunnel through a reverse proxy.
// ignore_for_file: avoid_print
@Skip('needs the server at 127.0.0.1:8880 and a disposable test user')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fbsync_desktop/src/sync/sync_coordinator.dart';
import 'package:fbsync_desktop/src/sync/syncthing_binary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/server.dart';

const mb = 1024 * 1024;

/// A TCP relay that can be slow, cut, shut, or impatient with silence.
class Relay {
  Relay(this.host, this.port, {this.delay = Duration.zero, this.idle});

  final String host;
  final int port;
  final Duration delay;
  final Duration? idle;
  final _open = <Socket>{};
  late int listenPort;
  ServerSocket? _server;
  int accepted = 0;
  int idleCuts = 0;

  Future<void> start([int at = 0]) async {
    _server = await ServerSocket.bind('127.0.0.1', at);
    listenPort = _server!.port;
    _server!.listen((a) async {
      accepted++;
      try {
        final b = await Socket.connect(host, port);
        for (final s in [a, b]) {
          s.setOption(SocketOption.tcpNoDelay, true);
          _open.add(s);
          unawaited(s.done.then((_) {}, onError: (_) {}));
        }
        Timer? silence;
        void end() {
          silence?.cancel();
          _open
            ..remove(a)
            ..remove(b);
          a.destroy();
          b.destroy();
        }

        void alive() {
          if (idle == null) return;
          silence?.cancel();
          silence = Timer(idle!, () {
            idleCuts++;
            end();
          });
        }

        alive();
        // In flight at most 16 MB each way, like a long fat pipe.
        Stream<List<int>> slow(Socket s) async* {
          final queue = StreamController<(DateTime, List<int>)>();
          var held = 0;
          late StreamSubscription<List<int>> sub;
          sub = s.listen(
            (d) {
              alive();
              held += d.length;
              queue.add((DateTime.now().add(delay), d));
              if (held > 16 * mb && !sub.isPaused) sub.pause();
            },
            onDone: queue.close,
            onError: (_) => queue.close(),
          );
          await for (final (at, d) in queue.stream) {
            final wait = at.difference(DateTime.now());
            if (wait > Duration.zero) await Future<void>.delayed(wait);
            yield d;
            held -= d.length;
            if (held < 8 * mb && sub.isPaused) sub.resume();
          }
        }

        unawaited(
          a.addStream(slow(b)).then((_) => end(), onError: (_) => end()),
        );
        unawaited(
          b.addStream(slow(a)).then((_) => end(), onError: (_) => end()),
        );
      } catch (_) {
        a.destroy();
      }
    });
  }

  void cut() {
    for (final s in _open.toList()) {
      s.destroy();
    }
  }

  Future<void> shut() async {
    await _server?.close();
    cut();
  }
}

/// The real API, except for where it says sync can be dialled.
class _Api extends SyncApi {
  _Api(super.client, this.direct, this._tunnelClient);

  String direct;
  final SyncApi _tunnelClient;

  @override
  Future<({String deviceId, String syncAddress, bool tunnel})>
  serverDevice() async {
    final real = await super.serverDevice();
    return (deviceId: real.deviceId, syncAddress: direct, tunnel: real.tunnel);
  }

  @override
  Future<WebSocket> openTunnel() => _tunnelClient.openTunnel();
}

typedef _Run = ({
  SyncCoordinator c,
  _Api api,
  FilesApi files,
  LvSyncFolder folder,
  Directory local,
  String name,
  Future<String> Function() via,
});

void main() {
  final rnd = Random(7);
  List<int> data(int n) => List.generate(n, (_) => rnd.nextInt(256));

  Future<void> withSync(
    String name,
    String direct,
    Relay tunnelRelay,
    Future<void> Function(_Run) body,
  ) async {
    await tunnelRelay.start();
    final client = LvApiClient(baseUrl: testServer);
    final auth = AuthApi(client);
    await auth.login(
      Platform.environment['LV_OD_USER']!,
      Platform.environment['LV_OD_PASSWORD']!,
    );
    final relayed = LvApiClient(
      baseUrl: 'http://127.0.0.1:${tunnelRelay.listenPort}',
    )..token = client.token;
    final api = _Api(client, direct, SyncApi(relayed));
    final files = FilesApi(client);
    final before = {for (final d in await api.listDevices()) d.id};
    final home = Directory.systemTemp.createTempSync('tunel_');
    final local = Directory('${home.path}/pasta')..createSync();
    final c = SyncCoordinator(
      syncApi: api,
      filesApi: files,
      syncthingBinaryPath: resolveSyncthingBinaryPath(),
      homeDir: '${home.path}/st',
      deviceName: 'teste-tunel',
    );
    Future<String> via() async {
      final http = HttpClient();
      final req = await http.getUrl(
        Uri.parse('${c.engine.baseUrl}/rest/system/connections'),
      );
      req.headers.set('X-API-Key', c.engine.apiKeyForTest);
      final all = jsonDecode(
        await (await req.close()).transform(utf8.decoder).join(),
      );
      http.close();
      final s = (all['connections'] as Map)[c.serverDeviceId] as Map?;
      return s?['connected'] == true ? '${s!['address']}' : 'desconectado';
    }

    LvSyncFolder? folder;
    final path = 'zz-tunel-$name';
    try {
      await files.createDirectory('/$path');
      await c.ensureReady();
      folder = await c.createFolder(
        label: path,
        serverPath: path,
        mode: LvSyncMode.bidirectional,
        localPath: local.path,
      );
      await body((
        c: c,
        api: api,
        files: files,
        folder: folder,
        local: local,
        name: path,
        via: via,
      ));
    } finally {
      final f = folder;
      if (f != null) await c.deleteFolder(f, deleteFiles: true);
      await c.dispose();
      await tunnelRelay.shut();
      for (final d in await api.listDevices()) {
        if (!before.contains(d.id)) await api.revokeDevice(d.id);
      }
      home.deleteSync(recursive: true);
    }
  }

  Future<double> until(Future<bool> Function() done, {int secs = 300}) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed.inSeconds < secs) {
      if (await done()) return sw.elapsedMilliseconds / 1000;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('nao terminou em $secs s');
  }

  /// Sends [n] files of 20 MB up, then the same down; checks every byte.
  Future<void> exchange(_Run r, int n, {void Function(int pct)? onTick}) async {
    final names = [for (var i = 0; i < n; i++) 'u$i.bin'];
    for (final x in names) {
      File('${r.local.path}/$x').writeAsBytesSync(data(20 * mb));
    }
    await r.c.engine.rescanFolder(r.folder.stFolderId);
    final sent = await until(() async {
      final p = await r.c.engine.folderCompletion(
        r.folder.stFolderId,
        device: r.c.serverDeviceId,
      );
      final left = p.needBytes;
      onTick?.call(100 - left * 100 ~/ (n * 20 * mb));
      if (left > 0) return false;
      final there = (await r.files.get('/${r.name}')).items;
      return there.where((e) => e.size == 20 * mb).length >= n;
    });
    print(
      '${r.name}: enviou ${n * 20} MB em ${sent.toStringAsFixed(1)} s '
      '(${(n * 20 / sent).toStringAsFixed(1)} MB/s) via ${await r.via()}',
    );
    final down = [for (var i = 0; i < n; i++) 'd$i.bin'];
    for (final x in down) {
      await r.files.upload('/${r.name}/$x', data(20 * mb));
    }
    final got = await until(
      () async => down.every((x) => File('${r.local.path}/$x').existsSync()),
    );
    print(
      '${r.name}: terminou de baixar ${n * 20} MB '
      '${got.toStringAsFixed(1)} s depois do ultimo envio a API',
    );
    for (final x in [...names, ...down]) {
      final remote = await r.files.raw('/${r.name}/$x');
      expect(
        base64Encode(remote) ==
            base64Encode(File('${r.local.path}/$x').readAsBytesSync()),
        isTrue,
        reason: x,
      );
    }
    print('${r.name}: ${n * 2} arquivos identicos nos dois lados');
  }

  Relay toApi({Duration delay = Duration.zero, Duration? idle}) {
    final proxy = (Platform.environment['FB_TUNNEL_PROXY'] ?? '').split(':');
    return proxy.length == 2
        ? Relay(proxy[0], int.parse(proxy[1]), delay: delay, idle: idle)
        : Relay(
            Uri.parse(testServer).host,
            Uri.parse(testServer).port,
            delay: delay,
            idle: idle,
          );
  }

  Future<Relay> toSync({Duration delay = Duration.zero}) async {
    final client = LvApiClient(baseUrl: testServer);
    await AuthApi(client).login(
      Platform.environment['LV_OD_USER']!,
      Platform.environment['LV_OD_PASSWORD']!,
    );
    final at = Uri.parse((await SyncApi(client).serverDevice()).syncAddress);
    final relay = Relay(at.host, at.port, delay: delay);
    await relay.start();
    return relay;
  }

  const slow = Duration(milliseconds: 20);
  const limit = Timeout(Duration(minutes: 14));

  test('direto', () async {
    final sync = await toSync();
    await withSync('direto', 'tcp://127.0.0.1:${sync.listenPort}', toApi(), (
      r,
    ) async {
      await exchange(r, 10);
      expect(await r.via(), endsWith(':${sync.listenPort}'));
    });
    await sync.shut();
  }, timeout: limit);

  test('tunel', () async {
    final relay = toApi();
    await withSync('tunel', '', relay, (r) async {
      await exchange(r, 10);
      expect(relay.accepted, greaterThan(0));
    });
  }, timeout: limit);

  test('direto-40ms', () async {
    final sync = await toSync(delay: slow);
    await withSync(
      'direto-40ms',
      'tcp://127.0.0.1:${sync.listenPort}',
      toApi(),
      (r) => exchange(r, 10),
    );
    await sync.shut();
  }, timeout: limit);

  test('tunel-40ms', () async {
    await withSync(
      'tunel-40ms',
      '',
      toApi(delay: slow),
      (r) => exchange(r, 10),
    );
  }, timeout: limit);

  test('quedas no meio do envio', () async {
    final relay = toApi(delay: slow);
    await withSync('quedas', '', relay, (r) async {
      var cuts = 0;
      await exchange(
        r,
        10,
        onTick: (pct) {
          if (cuts < 3 && pct >= 20 + cuts * 20 && pct < 100) {
            cuts++;
            print('zz-tunel-quedas: queda $cuts em $pct%');
            relay.cut();
          }
        },
      );
      expect(cuts, greaterThan(0));
    });
  }, timeout: limit);

  test('proxy que corta o silencio aos 45 s', () async {
    final relay = toApi(idle: const Duration(seconds: 45));
    await withSync('ocioso', '', relay, (r) async {
      await until(() async => await r.via() != 'desconectado', secs: 60);
      final first = relay.accepted;
      await Future<void>.delayed(const Duration(seconds: 150));
      print(
        'ocioso: cortes=${relay.idleCuts} conexoes=$first->${relay.accepted}',
      );
      expect(relay.idleCuts, 0);
      expect(await r.via(), isNot('desconectado'));
      File('${r.local.path}/depois.txt').writeAsStringSync('ok');
      final t = await until(
        () async =>
            (await r.files.get('/${r.name}')).items
                .any((e) => e.name == 'depois.txt'),
        secs: 30,
      );
      print('ocioso: mudanca chegou ao servidor em $t s');
    });
  }, timeout: limit);

  test('a porta direta cai: vai para o tunel sozinho', () async {
    final sync = await toSync();
    final relay = toApi();
    await withSync('troca', 'tcp://127.0.0.1:${sync.listenPort}', relay, (
      r,
    ) async {
      await until(() async => await r.via() != 'desconectado', secs: 60);
      expect(relay.accepted, 0);
      await sync.shut();
      final t = await until(
        () async => relay.accepted > 0 && await r.via() != 'desconectado',
        secs: 120,
      );
      print('troca: pelo tunel ${t.toStringAsFixed(1)} s depois da queda');
      await exchange(r, 2);
    });
  }, timeout: limit);

  test('servidor fora do ar por 20 s: volta sozinho', () async {
    final relay = toApi();
    await withSync('volta', '', relay, (r) async {
      await until(() async => await r.via() != 'desconectado', secs: 60);
      final port = relay.listenPort;
      await relay.shut();
      await Future<void>.delayed(const Duration(seconds: 20));
      await relay.start(port);
      final t = await until(() async => await r.via() != 'desconectado');
      print('volta: reconectou ${t.toStringAsFixed(1)} s depois');
      await exchange(r, 2);
    });
  }, timeout: limit);
}
