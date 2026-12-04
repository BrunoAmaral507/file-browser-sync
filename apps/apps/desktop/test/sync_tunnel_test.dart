import 'dart:async';
import 'dart:io';

import 'package:fbsync_desktop/src/sync/sync_tunnel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late SyncTunnel tunnel;
  late DateTime clock;
  var asked = 0;
  var refuse = false;

  setUp(() async {
    asked = 0;
    refuse = false;
    clock = DateTime(2026, 12, 1);
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((request) async {
      asked++;
      if (refuse) {
        request.response.statusCode = 401;
        await request.response.close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(request);
      ws.listen(ws.add); // echo
    });
    tunnel = SyncTunnel(
      () => WebSocket.connect('ws://127.0.0.1:${server.port}'),
      now: () => clock,
    );
    await tunnel.start();
  });

  tearDown(() async {
    await tunnel.stop();
    await server.close(force: true);
  });

  Future<Socket> dial() {
    final uri = Uri.parse(tunnel.address);
    return Socket.connect(uri.host, uri.port);
  }

  /// Connects and waits for the tunnel to hang up.
  Future<void> dialUntilClosed() async {
    final s = await dial();
    await s.drain<void>().timeout(const Duration(seconds: 5), onTimeout: () {});
    s.destroy();
  }

  test('carries bytes both ways', () async {
    final s = await dial();
    s.add(List.filled(300000, 7));
    var got = 0;
    await for (final d in s) {
      got += d.length;
      if (got == 300000) break;
    }
    expect(got, 300000);
    s.destroy();
  });

  test('drop and stop end what is open, without throwing', () async {
    for (final end in [() async => tunnel.drop(), tunnel.stop]) {
      final s = await dial();
      s.add([1]);
      final it = StreamIterator(s);
      await it.moveNext();
      expect(tunnel.openCount, 1);
      await end();
      expect(
        await it
            .moveNext()
            .timeout(const Duration(seconds: 5))
            .catchError((_) => false),
        isFalse,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(tunnel.openCount, 0);
    }
  });

  test('a server that refuses is not asked again on every dial', () async {
    refuse = true;
    for (var i = 0; i < 5; i++) {
      await dialUntilClosed();
    }
    expect(asked, 1);

    clock = clock.add(const Duration(seconds: 31));
    refuse = false;
    final s = await dial();
    s.add([1]);
    await s.first.timeout(const Duration(seconds: 5));
    expect(asked, 2);
    s.destroy();
  });
}
