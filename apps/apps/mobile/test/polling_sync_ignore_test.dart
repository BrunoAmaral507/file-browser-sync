// "Itens ignorados" in PollingSyncEngine, against a server in memory. What
// has to hold: ignoring something, or no longer ignoring it, never deletes
// anything on either side.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fbsync_mobile/src/sync/polling_sync_engine.dart';
import 'package:fbsync_mobile/src/sync/sync_state_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lv_api_client/lv_api_client.dart';

/// Files by path; null content = a folder. Every write moves the clock, as
/// on a real server.
class _Server {
  final tree = <String, String?>{};
  final times = <String, DateTime>{};
  var clock = DateTime.utc(2026, 12, 1);
  final log = <String>[];

  void put(String path, String? content) {
    final parts = path.split('/');
    for (var i = 1; i < parts.length; i++) {
      tree.putIfAbsent(parts.take(i).join('/'), () => null);
    }
    tree[path] = content;
    times[path] = clock = clock.add(const Duration(seconds: 2));
  }

  void remove(String path) =>
      tree.removeWhere((k, _) => k == path || k.startsWith('$path/'));

  PollingSyncEngine engine() => PollingSyncEngine(
    FilesApi(LvApiClient(baseUrl: 'http://x', httpClient: MockClient(_answer))),
  );

  Future<http.Response> _answer(http.Request req) async {
    final url = Uri.decodeComponent(req.url.path);
    final raw = url.startsWith('/api/raw/');
    final path = url
        .replaceFirst(RegExp(r'^/api/(resources|raw)/p/?'), '')
        .replaceAll(RegExp(r'/$'), '');
    if (req.method == 'DELETE') {
      log.add('DELETE $path');
      remove(path);
      return http.Response('', 204);
    }
    if (req.method == 'POST') {
      if (url.endsWith('/')) {
        log.add('MKDIR $path');
        if (!tree.containsKey(path)) put(path, null);
      } else {
        log.add('PUT $path');
        put(path, utf8.decode(req.bodyBytes));
      }
      return http.Response('{}', 200);
    }
    if (raw) {
      log.add('GET $path');
      return http.Response(tree[path]!, 200);
    }
    Map<String, dynamic> item(String p) => {
      'path': '/p/$p',
      'name': p.split('/').last,
      'isDir': tree[p] == null,
      'size': tree[p]?.length ?? 0,
      'modified': (times[p] ?? clock).toIso8601String(),
    };
    if (tree[path] != null) {
      return http.Response(
        jsonEncode(item(path)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    final prefix = path.isEmpty ? '' : '$path/';
    return http.Response(
      jsonEncode({
        'path': '/p/$path',
        'name': path.split('/').last,
        'isDir': true,
        'size': 0,
        'modified': clock.toIso8601String(),
        'items': [
          for (final k in tree.keys)
            if (k.startsWith(prefix) &&
                k != path &&
                !k.substring(prefix.length).contains('/'))
              item(k),
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

void main() {
  late Directory dir;
  late _Server server;
  late SyncFolderState state;
  var localClock = DateTime.utc(2026, 11, 1);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fbsync-ignore-');
    File('${dir.path}/.fbsync-sync-marker').createSync();
    server = _Server();
    state = SyncFolderState(localPath: dir.path);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File local(String p) => File('${dir.path}/$p');

  void write(String p, String text) {
    local(p)
      ..createSync(recursive: true)
      ..writeAsStringSync(text)
      ..setLastModifiedSync(
        localClock = localClock.add(const Duration(seconds: 2)),
      );
  }

  Map<String, String> here() => {
    for (final f in dir.listSync(recursive: true).whereType<File>())
      if (!f.path.contains('.fbsync'))
        f.path.substring(dir.path.length + 1).replaceAll(r'\', '/'): f
            .readAsStringSync(),
  };

  Future<SyncSummary> sync(
    List<String> rules, {
    LvSyncMode mode = LvSyncMode.bidirectional,
  }) {
    server.log.clear();
    // Through JSON and back, as between two real passes.
    state = SyncFolderState.fromJson(
      jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>,
    );
    return server.engine().syncOnce(
      serverPath: 'p',
      mode: mode,
      state: state,
      ignore: IgnoreRules.parse(rules),
    );
  }

  test('an ignored file is neither sent nor fetched', () async {
    write('a.tmp', 'daqui');
    write('a.txt', 'daqui');
    server.put('b.tmp', 'de la');
    server.put('b.txt', 'de la');
    final s = await sync(['*.tmp']);
    expect(server.tree.keys, unorderedEquals(['a.txt', 'b.txt', 'b.tmp']));
    expect(here().keys, unorderedEquals(['a.tmp', 'a.txt', 'b.txt']));
    expect((s.uploaded, s.downloaded, s.failed), (1, 1, 0));
  });

  test('an ignored folder keeps out everything inside, empty or not', () async {
    write('build/x.o', '1');
    Directory('${dir.path}/build/vazia').createSync();
    server.put('build/y.o', '2');
    await sync(['/build']);
    expect(server.log, isEmpty);
    expect(here(), {'build/x.o': '1'});
  });

  test('"!" brings one file back from an ignored folder', () async {
    write('build/x.o', '1');
    write('build/LEIA.txt', '2');
    await sync(['!/build/LEIA.txt', '/build']);
    expect(server.tree['build/LEIA.txt'], '2');
    expect(server.tree.containsKey('build/x.o'), isFalse);
  });

  for (final mode in LvSyncMode.values) {
    test('starting to ignore deletes nothing ($mode)', () async {
      write('a.tmp', '1');
      server.put('b.tmp', '2');
      server.put('d/c.tmp', '3');
      await sync([], mode: mode);
      final beforeHere = here(), beforeThere = {...server.tree};
      await sync(['*.tmp', '/d'], mode: mode);
      await sync(['*.tmp', '/d'], mode: mode);
      expect(server.log, isEmpty);
      expect(here(), beforeHere);
      expect(server.tree, beforeThere);
    });

    test('deleting an ignored file on one side leaves the other, now and '
        'after it is no longer ignored ($mode)', () async {
      for (final n in ['a.tmp', 'b.tmp']) {
        write(n, n);
        server.put(n, n);
      }
      // Both known on both sides.
      await sync([]);
      await sync(['*.tmp'], mode: mode);
      local('a.tmp').deleteSync();
      server.remove('b.tmp');
      await sync(['*.tmp'], mode: mode);
      expect(server.tree.containsKey('a.tmp'), isTrue);
      expect(here().containsKey('b.tmp'), isTrue);
      await sync([], mode: mode);
      await sync([], mode: mode);
      expect(server.tree.containsKey('a.tmp'), isTrue, reason: 'server side');
      expect(here().containsKey('b.tmp'), isTrue, reason: 'phone side');
    });
  }

  test('deleted while ignored, and the rule removed before the next pass: '
      'it comes back instead of being deleted', () async {
    write('a.tmp', '1');
    await sync([]);
    await sync(['*.tmp']);
    local('a.tmp').deleteSync();
    await sync([]);
    expect(here()['a.tmp'], '1');
    expect(server.tree['a.tmp'], '1');
  });

  test('no longer ignored and untouched: nothing moves, no conflict', () async {
    write('a.tmp', '1');
    await sync([]);
    await sync(['*.tmp']);
    final s = await sync([]);
    expect(server.log, isEmpty);
    expect(s.conflicts, 0);
  });

  test('no longer ignored and changed here: the change goes up', () async {
    write('a.tmp', '1');
    await sync([]);
    await sync(['*.tmp']);
    write('a.tmp', 'novo');
    final s = await sync([]);
    expect(server.tree['a.tmp'], 'novo');
    expect(s.conflicts, 0);
  });

  test('no longer ignored and changed on both sides: both are kept', () async {
    write('a.tmp', '1');
    await sync([]);
    await sync(['*.tmp']);
    write('a.tmp', 'daqui!');
    server.put('a.tmp', 'de la');
    final s = await sync([]);
    expect(s.conflicts, 1);
    expect(here().values, containsAll(['daqui!', 'de la']));
  });

  test('a folder deleted here with an ignored file only on the server is '
      'not deleted there', () async {
    write('d/a.txt', '1');
    await sync(['*.tmp']);
    server.put('d/so-la.tmp', 'x');
    Directory('${dir.path}/d').deleteSync(recursive: true);
    await sync(['*.tmp']);
    expect(server.tree['d/so-la.tmp'], 'x');
    expect(server.tree.containsKey('d/a.txt'), isFalse);
  });

  test('a folder deleted on the server with an ignored file only here keeps '
      'it', () async {
    write('d/a.txt', '1');
    await sync(['*.tmp']);
    write('d/so-aqui.tmp', 'x');
    server.remove('d');
    await sync(['*.tmp']);
    expect(here(), {'d/so-aqui.tmp': 'x'});
  });

  // Thousands of random edits, deletions and rule changes on both sides.
  // Whatever the order, a pass must leave every ignored file exactly as it
  // was, and the first pass after a rule goes must not delete what it kept.
  test('random: no pass ever touches or loses an ignored file', () async {
    const names = ['a.tmp', 'b.txt', 'd/a.tmp', 'd/b.txt', 'd/e/c.tmp', 'x/y'];
    const ruleSets = [
      <String>[],
      ['*.tmp'],
      ['/d'],
      ['!/d/b.txt', '/d'],
      ['x/', '*.txt'],
      ['*'],
    ];
    for (final mode in LvSyncMode.values) {
      for (var seed = 0; seed < 25; seed++) {
        final rnd = Random(seed);
        dir.listSync().forEach((e) {
          if (!e.path.contains('.fbsync')) e.deleteSync(recursive: true);
        });
        server = _Server();
        state = SyncFolderState(localPath: dir.path);
        var rules = ruleSets[0];
        final steps = <String>[];
        for (var step = 0; step < 30; step++) {
          final previous = IgnoreRules.parse(rules);
          for (var k = 0; k < rnd.nextInt(4); k++) {
            final n = names[rnd.nextInt(names.length)];
            final text = 'v${rnd.nextInt(99999)}';
            switch (rnd.nextInt(4)) {
              case 0:
                write(n, text);
                steps.add('aqui $n');
              case 1:
                server.put(n, text);
                steps.add('la $n');
              case 2:
                if (local(n).existsSync()) local(n).deleteSync();
                steps.add('apaga aqui $n');
              case 3:
                server.remove(n);
                steps.add('apaga la $n');
            }
          }
          if (rnd.nextInt(3) == 0) {
            rules = ruleSets[rnd.nextInt(ruleSets.length)];
            steps.add('regras $rules');
          }
          final now = IgnoreRules.parse(rules);
          final beforeHere = here();
          final beforeThere = {...server.tree}
            ..removeWhere((_, v) => v == null);
          final s = await sync(rules, mode: mode);
          final afterHere = here();
          String why(String n) => '$mode seed $seed: $n\n${steps.join('\n')}';
          expect(s.failed, 0, reason: why('${s.failureReason}'));
          for (final n in names) {
            if (now.ignores(n)) {
              expect(afterHere[n], beforeHere[n], reason: why(n));
              expect(server.tree[n], beforeThere[n], reason: why(n));
            } else if (previous.ignores(n)) {
              if (beforeHere.containsKey(n)) {
                expect(afterHere, contains(n), reason: why(n));
              }
              if (beforeThere.containsKey(n)) {
                expect(server.tree, contains(n), reason: why(n));
              }
            }
          }
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
