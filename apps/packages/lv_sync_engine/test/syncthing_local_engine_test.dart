import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:lv_sync_engine/lv_sync_engine.dart';
import 'package:test/test.dart';

/// Locates the binary produced by scripts/build-syncthing.sh (or, on Windows,
/// scripts/build-syncthing.ps1), relative to this package
/// (apps/packages/lv_sync_engine -> repo root -> dist/...). Mirrors the Go
/// tests' own skip-if-not-built convention: without the binary every test
/// here is skipped instead of failing.
String? _binaryPath() {
  final path = Directory.current.path;
  final repoRoot = Directory('$path/../../..').resolveSymbolicLinksSync();
  // The build script names the output directory after GOOS-GOARCH, so each
  // system looks for the one it can actually run.
  final target = Platform.isWindows ? 'windows-amd64' : 'linux-amd64';
  final name = Platform.isWindows ? 'syncthing.exe' : 'syncthing';
  final candidate = File('$repoRoot/dist/syncthing/$target/$name');
  return candidate.existsSync() ? candidate.path : null;
}

Future<Map<String, dynamic>> _restGet(
  String baseUrl,
  String path,
  String apiKeyHeaderValue,
) async {
  final resp = await http.get(
    Uri.parse('$baseUrl$path'),
    headers: {'X-API-Key': apiKeyHeaderValue},
  );
  return jsonDecode(resp.body) as Map<String, dynamic>;
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

void main() {
  final binaryPath = _binaryPath();

  group('SyncthingLocalEngine', () {
    late Directory tempHome;
    SyncthingLocalEngine? engine;

    setUp(() {
      tempHome = Directory.systemTemp.createTempSync('lv_sync_engine_test_');
    });

    tearDown(() async {
      await engine?.stop();
      if (tempHome.existsSync()) tempHome.deleteSync(recursive: true);
    });

    test(
      'start() becomes healthy and exposes a real device ID',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        expect(engine!.isRunning, isTrue);
        expect(engine!.deviceId, isNotEmpty);
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    // Syncthing holds a lock on its home directory, and anything of ours that
    // survives stop() makes the next start fail on that lock — the failure
    // that once cost the server ≈15k "Failed to acquire lock", back when
    // "serve" was a monitor plus a child and a kill reached only the monitor.
    // It runs as one process now (STMONITORED), but the guarantee this test
    // checks is the same one and is what matters: on Windows there is no
    // signal to send, so the graceful way out is the REST shutdown stop()
    // asks for, and this proves it actually let go.
    test(
      'stop() leaves nothing holding the home directory: it starts again',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();
        final firstDeviceId = engine!.deviceId;
        await engine!.stop();
        expect(engine!.isRunning, isFalse);

        // Same home directory, on purpose.
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath,
          homeDir: tempHome.path,
        );
        await engine!.start();

        expect(engine!.isRunning, isTrue);
        // Same identity: it is the same engine coming back, not a new one on
        // a half-wiped home.
        expect(engine!.deviceId, firstDeviceId);
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'stop() while it is still starting leaves nothing behind',
      () async {
        for (final wait in [0, 30, 300]) {
          engine = SyncthingLocalEngine(
            binaryPath: binaryPath!,
            homeDir: tempHome.path,
          );
          final failed = expectLater(
            engine!.start(),
            throwsA(isA<SyncthingEngineException>()),
          );
          await Future<void>.delayed(Duration(milliseconds: wait));
          await engine!.stop();
          await failed;
          expect(engine!.isRunning, isFalse);
        }
        // The home directory is free: a second instance could not take it.
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'a process that died on its own can be started again, and events() '
      'goes on',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();
        final id = engine!.deviceId;
        final seen = <int>[];
        final sub = engine!
            .events(types: const ['ConfigSaved'])
            .listen((_) => seen.add(1));
        // Behind the engine's back, as a crash would be.
        await http.post(
          Uri.parse('${engine!.baseUrl}/rest/system/shutdown'),
          headers: {'X-API-Key': engine!.apiKeyForTest},
        );
        for (var i = 0; i < 100 && engine!.isRunning; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(engine!.isRunning, isFalse);

        await engine!.start();
        expect(engine!.deviceId, id);
        seen.clear();
        await engine!.applyPrivateNetworking();
        for (var i = 0; i < 100 && seen.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(seen, isNotEmpty);
        await sub.cancel().timeout(
          const Duration(seconds: 1),
          onTimeout: () {},
        );
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'setDeviceAddresses makes the server dialable instead of discovered',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        // A real, well-formed ID (Syncthing checks the check digits and
        // refuses anything else); this one is from its own test suite.
        const serverId =
            'P56IOI7-MZJNU2Y-IQGDREY-DM2MGTI-MGL3BXN-PQ6W5BM-TBBZ4TJ-XZWICQ2';
        await engine!.addDevice(deviceId: serverId, name: 'Servidor');

        // What a device looks like before anyone gives it an address: this
        // is the state every install paired before this existed is in, and
        // it means "go find it" — local broadcast, the public discovery
        // servers or a public relay, none of which crosses a NAT alone.
        var config = await _restGet(
          engine!.baseUrl,
          '/rest/config/devices/$serverId',
          engine!.apiKeyForTest,
        );
        expect(config['addresses'], ['dynamic']);

        await engine!.setDeviceAddresses(serverId, const [
          'dynamic',
          'tcp://servidor.exemplo:22000',
        ]);

        config = await _restGet(
          engine!.baseUrl,
          '/rest/config/devices/$serverId',
          engine!.apiKeyForTest,
        );
        expect(config['addresses'], [
          'dynamic',
          'tcp://servidor.exemplo:22000',
        ]);
        // The PATCH may not have cost the device anything else: a PUT here
        // would have reset the name to the default device's.
        expect(config['name'], 'Servidor');
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'addFolder registers a real folder with Syncthing',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        final localDir = Directory('${tempHome.path}/synced')..createSync();

        await engine!.addFolder(
          id: 'teste-pasta',
          label: 'Teste',
          localPath: localDir.path,
          syncthingType: 'sendreceive',
          deviceIds: const [],
        );

        // Ground truth: ask Syncthing directly, not our own bookkeeping.
        final config = await _restGet(
          engine!.baseUrl,
          '/rest/config/folders/teste-pasta',
          engine!.apiKeyForTest,
        );
        expect(config['path'], localDir.path);
        expect(config['type'], 'sendreceive');
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'local ignores round-trip and stay on this engine',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        final localDir = Directory('${tempHome.path}/synced3')..createSync();
        await engine!.addFolder(
          id: 'teste-pasta-3',
          label: 'Teste 3',
          localPath: localDir.path,
          syncthingType: 'sendreceive',
          deviceIds: const [],
        );
        expect(await engine!.localIgnores('teste-pasta-3'), isEmpty);

        await engine!.setLocalIgnores('teste-pasta-3', ['/Filmes']);
        expect(await engine!.localIgnores('teste-pasta-3'), ['/Filmes']);
        // Written to the folder's own .stignore on this computer.
        expect(
          File('${localDir.path}/.stignore').readAsStringSync(),
          contains('/Filmes'),
        );

        await engine!.setLocalIgnores('teste-pasta-3', const []);
        expect(await engine!.localIgnores('teste-pasta-3'), isEmpty);
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'globalFiles lists files in subfolders; a file only here is not safe '
      'to free',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        final localDir = Directory('${tempHome.path}/synced4')..createSync();
        File('${localDir.path}/Docs/a.txt')
          ..createSync(recursive: true)
          ..writeAsStringSync('12345');
        await engine!.addFolder(
          id: 'teste-pasta-4',
          label: 'Teste 4',
          localPath: localDir.path,
          syncthingType: 'sendreceive',
          deviceIds: const [],
        );
        var files = <String, GlobalFile>{};
        for (var i = 0; i < 30 && !files.containsKey('Docs/a.txt'); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          files = await engine!.globalFiles('teste-pasta-4');
        }
        expect(files.keys, ['Docs/a.txt']);
        expect(files['Docs/a.txt']!.size, 5);
        // No server has it: deleting it here would lose it.
        expect(
          await engine!.isSafelyOnServer(
            'teste-pasta-4',
            'Docs/a.txt',
            serverDeviceId:
                'AAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA-AAAAAAA-'
                'AAAAAAA-AAAAAAA',
          ),
          isFalse,
        );
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'removeFolder unregisters it',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        final localDir = Directory('${tempHome.path}/synced2')..createSync();
        await engine!.addFolder(
          id: 'teste-pasta-2',
          label: 'Teste 2',
          localPath: localDir.path,
          syncthingType: 'sendreceive',
          deviceIds: const [],
        );

        await engine!.removeFolder('teste-pasta-2');

        final resp = await http.get(
          Uri.parse('${engine!.baseUrl}/rest/config/folders/teste-pasta-2'),
          headers: {'X-API-Key': engine!.apiKeyForTest},
        );
        expect(resp.statusCode, 404);
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'folderCompletion reports 100% for a fresh empty folder with no peers',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        final localDir = Directory('${tempHome.path}/synced3')..createSync();
        await engine!.addFolder(
          id: 'teste-pasta-3',
          label: 'Teste 3',
          localPath: localDir.path,
          syncthingType: 'sendreceive',
          deviceIds: const [],
        );

        final completion = await engine!.folderCompletion('teste-pasta-3');

        // An empty folder with nothing to fetch always reports 100% — see
        // third_party/syncthing/lib/model/model.go setCompletionPct (globalBytes == 0
        // short-circuits to 100 regardless of needBytes).
        expect(completion.completion, 100);
        expect(completion.globalBytes, 0);
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'folderCompletion(device: myOwnId) matches omitting device entirely',
      () async {
        // Regression: the progress bar always read 100% because it only
        // ever asked "how complete is MY OWN copy" — trivially always 100%
        // while this device is the one SENDING (it already has the data).
        // The fix lets a caller ask about a specific peer's completion
        // instead; this pins down that passing this engine's own device ID
        // explicitly is equivalent to the local-device default, so the two
        // code paths (implicit vs explicit device) can't silently diverge.
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        final localDir = Directory('${tempHome.path}/synced4')..createSync();
        await engine!.addFolder(
          id: 'teste-pasta-4',
          label: 'Teste 4',
          localPath: localDir.path,
          syncthingType: 'sendreceive',
          deviceIds: const [],
        );

        final implicit = await engine!.folderCompletion('teste-pasta-4');
        final explicit = await engine!.folderCompletion(
          'teste-pasta-4',
          device: engine!.deviceId,
        );

        expect(explicit.completion, implicit.completion);
        expect(explicit.globalBytes, implicit.globalBytes);
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    test(
      'applyPrivateNetworking takes a free port and drops the public servers',
      () async {
        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        final before = await _restGet(
          engine!.baseUrl,
          '/rest/config/options',
          engine!.apiKeyForTest,
        );
        // What every install starts as, and the reason this exists: the
        // fixed 22000 collides with any other Syncthing on the machine.
        expect(before['listenAddresses'], ['default']);
        expect(before['globalAnnounceEnabled'], isTrue);
        expect(before['relaysEnabled'], isTrue);

        await engine!.applyPrivateNetworking();

        final after = await _restGet(
          engine!.baseUrl,
          '/rest/config/options',
          engine!.apiKeyForTest,
        );
        expect(after['listenAddresses'], [
          'tcp://0.0.0.0:0',
          'quic://0.0.0.0:0',
        ]);
        expect(after['globalAnnounceEnabled'], isFalse);
        expect(after['relaysEnabled'], isFalse);
        expect(after['natEnabled'], isFalse);
        expect(after['crashReportingEnabled'], isFalse);
        // 0 would mean "not asked yet" and keep Syncthing prompting.
        expect(after['urAccepted'], -1);
        // Local discovery is deliberately untouched: a LAN broadcast
        // reaching nobody else, and the fallback when the address the
        // server published is not the one that works on this network.
        expect(after['localAnnounceEnabled'], isTrue);
        // PATCH, not PUT: an unrelated option keeps the value it had.
        // A PUT here would have reset it to Syncthing's default.
        expect(
          after['fsWatcherDelayS'] ?? after['progressUpdateIntervalS'],
          before['fsWatcherDelayS'] ?? before['progressUpdateIntervalS'],
        );

        // Port 0 is a request for a free one, not a listener on port 0:
        // what Syncthing actually bound has to be a real port, and not
        // the 22000 this test set out to stop using.
        final status = await _restGet(
          engine!.baseUrl,
          '/rest/system/status',
          engine!.apiKeyForTest,
        );
        final listeners =
            (status['connectionServiceStatus'] as Map<String, dynamic>?) ?? {};
        final bound = <int>[];
        for (final entry in listeners.values) {
          for (final addr
              in ((entry as Map<String, dynamic>)['lanAddresses']
                      as List<dynamic>? ??
                  const [])) {
            final port = Uri.parse(addr as String).port;
            if (port > 0) bound.add(port);
          }
        }
        expect(
          bound,
          isNotEmpty,
          reason: 'Syncthing reported no listening address at all',
        );
        expect(bound, isNot(contains(22000)));
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );

    // The API port is chosen by asking the system for a free one and letting
    // it go again, so another program can take it before Syncthing binds it.
    // Syncthing quits on the spot when that happens, and start() has to come
    // back on another port instead of polling a dead port for 20 s and then
    // blaming a timeout. Holding the port here is that race without a race.
    test(
      'start() comes back on another port when the chosen one is taken',
      () async {
        final taken = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        var calls = 0;
        SyncthingLocalEngine.debugPortPicker = () async {
          calls++;
          return calls == 1 ? taken.port : await _freePort();
        };
        addTearDown(() async {
          SyncthingLocalEngine.debugPortPicker = null;
          await taken.close();
        });

        engine = SyncthingLocalEngine(
          binaryPath: binaryPath!,
          homeDir: tempHome.path,
        );
        await engine!.start();

        expect(calls, greaterThan(1), reason: 'devia ter tentado outra porta');
        expect(engine!.deviceId, isNotEmpty);
        expect(engine!.baseUrl, isNot(contains('${taken.port}')));
      },
      skip: binaryPath == null
          ? 'binário do Syncthing não compilado (rode scripts/build-syncthing.sh)'
          : false,
    );
  });
}
