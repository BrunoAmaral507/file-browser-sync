import 'package:fbsync_desktop/src/sync/sync_route.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const direct = 'tcp://192.168.0.2:22000';
  const tunnel = 'tcp://127.0.0.1:5555';
  late List<List<String>> applied;
  late bool answers;
  late bool? up;
  late int drops;
  late DateTime clock;

  setUp(() {
    applied = [];
    answers = true;
    up = true;
    drops = 0;
    clock = DateTime(2026, 12, 1);
  });

  SyncRoute route({String d = direct, String? t = tunnel}) => SyncRoute(
    direct: d,
    tunnel: t,
    reachable: (_) async => answers,
    connected: () async => up,
    apply: (a) async => applied.add(a),
    dropTunnel: () => drops++,
    now: () => clock,
  );

  test('direct when it answers', () async {
    await route().start();
    expect(applied, [
      ['dynamic', direct],
    ]);
  });

  test('the tunnel when direct does not answer, or there is none', () async {
    answers = false;
    await route().start();
    answers = true;
    await route(d: '').start();
    expect(applied, [
      ['dynamic', tunnel],
      ['dynamic', tunnel],
    ]);
  });

  test('a server with no tunnel keeps working as before', () async {
    answers = false;
    up = false;
    final r = route(t: null);
    await r.start();
    for (var i = 0; i < 5; i++) {
      await r.tick();
    }
    expect(applied, [
      ['dynamic', direct],
    ]);
  });

  test('one missed check is not enough to change; two are', () async {
    final r = route();
    await r.start();
    up = false;
    await r.tick();
    up = true;
    await r.tick();
    up = false;
    await r.tick();
    expect(r.usingTunnel, isFalse);
    await r.tick();
    expect(applied.last, ['dynamic', tunnel]);
  });

  test('an engine that does not answer changes nothing', () async {
    final r = route();
    await r.start();
    up = null;
    for (var i = 0; i < 5; i++) {
      await r.tick();
    }
    expect(r.usingTunnel, isFalse);
  });

  test('goes back to direct when it answers again', () async {
    answers = false;
    final r = route();
    await r.start();
    answers = true;
    await r.tick();
    expect(r.usingTunnel, isTrue, reason: 'too soon');
    clock = clock.add(const Duration(minutes: 6));
    await r.tick();
    expect(applied.last, ['dynamic', direct]);
    expect(drops, 1);
  });

  test('an address that answers but is not our server is tried ever less '
      'often, so the tunnel is not cut every few minutes', () async {
    answers = false;
    final r = route();
    await r.start();
    answers = true;
    up = false;
    for (var t = 0; t < 24 * 60 * 6; t++) {
      clock = clock.add(const Duration(seconds: 10));
      await r.tick();
    }
    expect(drops, lessThan(30), reason: 'in a whole day');
  });
}
