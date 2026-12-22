import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

/// Thrown by [SyncthingLocalEngine] when a Syncthing REST call fails.
class SyncthingEngineException implements Exception {
  SyncthingEngineException(this.message);
  final String message;

  @override
  String toString() => 'SyncthingEngineException: $message';
}

/// Mirrors the response of Syncthing's own `GET /rest/db/completion` —
/// see third_party/syncthing/lib/model/model.go's FolderCompletion.Map(). [completion]
/// is 0-100, not 0.0-1.0.
class FolderCompletion {
  const FolderCompletion({
    required this.completion,
    required this.globalBytes,
    required this.needBytes,
    this.needItems = 0,
  });

  factory FolderCompletion.fromJson(Map<String, dynamic> json) =>
      FolderCompletion(
        completion: (json['completion'] as num).toDouble(),
        globalBytes: (json['globalBytes'] as num).toInt(),
        needBytes: (json['needBytes'] as num).toInt(),
        needItems: (json['needItems'] as num?)?.toInt() ?? 0,
      );

  final double completion;
  final int globalBytes;
  final int needBytes;

  /// Files (and folders) still missing on the device asked about.
  final int needItems;
}

/// One file in a folder's global index (see
/// [SyncthingLocalEngine.globalFiles]).
class GlobalFile {
  const GlobalFile({required this.size, required this.modified});

  final int size;
  final DateTime modified;
}

/// Runs a local Syncthing process (bundled with the desktop app) and talks to
/// it via its REST API, exactly the same relationship the server's own
/// syncthingmgr.Engine has with its sidecar — see
/// docs/decisoes/fork-e-sync.md. Never imports Syncthing's Go internals
/// (irrelevant here anyway, this is Dart), and never exposes the API key to
/// callers: every request this class makes sets it itself.
///
/// Unlike the server (which uses a unix socket), this binds to a loopback
/// TCP port — Dart's `http` package has no ergonomic unix-socket transport,
/// and loopback-only + a required API key gives the same practical
/// isolation for a single-user desktop process.
class SyncthingLocalEngine {
  SyncthingLocalEngine({required this.binaryPath, required this.homeDir});

  /// Path to the Syncthing binary bundled with this app (see
  /// docs/decisoes/fork-e-sync.md — never downloaded at runtime).
  final String binaryPath;

  /// Directory for this engine's own config/keys/index database. Distinct
  /// from any folder the user chooses to sync — this is the engine's own
  /// state, analogous to the server's syncthingmgr home dir.
  final String homeDir;

  Process? _process;
  bool _startupExited = false;
  bool _stopRequested = false;
  Future<void>? _starting;

  /// How many processes were started, for [events] to notice a new one.
  int _runs = 0;
  String? _apiKey;
  int? _port;
  String? _deviceId;

  String get baseUrl {
    final port = _port;
    if (port == null) throw StateError('SyncthingLocalEngine not started');
    return 'http://127.0.0.1:$port';
  }

  /// This device's own Syncthing ID — what the server needs to register it
  /// as a peer. Only valid after [start] completes.
  String get deviceId =>
      _deviceId ?? (throw StateError('SyncthingLocalEngine not started'));

  /// False too once the process died on its own; [start] brings it back.
  bool get isRunning => _process != null;

  /// Exposes the API key for tests that need to make ground-truth REST
  /// calls this class doesn't wrap a method for. Not meant for app code —
  /// every real call this class makes sets the key itself.
  String get apiKeyForTest => _apiKey!;

  /// Starts the process and blocks until it answers health checks and its
  /// device ID has been read.
  ///
  /// Tries again on another port when the process dies while starting. The
  /// API port is found by asking the system for a free one and letting it go
  /// again ([_findFreePort]), so another program on the machine can take it
  /// in between; Syncthing then cannot bind its API and quits on the spot,
  /// because a listener that fails during startup is fatal there
  /// (third_party/syncthing/lib/syncthing/syncthing.go, WaitForStart). A
  /// process that is alive but silent is never retried: it would be just as
  /// silent on another port, and three 20 s waits would only delay the error.
  Future<void> start() =>
      _starting ??= _start().whenComplete(() => _starting = null);

  Future<void> _start() async {
    if (_process != null) return;
    _stopRequested = false;
    for (var attempt = 1; ; attempt++) {
      try {
        await _startOnce();
        return;
      } on SyncthingEngineException {
        if (_stopRequested || attempt == 3 || !_startupExited) rethrow;
      }
    }
  }

  Future<void> _startOnce() async {
    _startupExited = false;
    _runs++;
    await Directory(homeDir).create(recursive: true);
    _apiKey = _randomApiKey();
    _port = await (debugPortPicker ?? _findFreePort)();

    final process = await Process.start(
      binaryPath,
      [
        'serve',
        '--home',
        homeDir,
        '--gui-address',
        '127.0.0.1:$_port',
        '--no-browser',
        '--no-restart',
        '--no-upgrade',
        '--no-port-probing',
      ],
      // STMONITORED: run as a single process. Without it "serve" is a monitor
      // with the real instance as its child, even with --no-restart, and a
      // kill that reaches only the monitor leaves the child holding the home
      // directory's lock. That bit hardest on Windows, where a kill is
      // TerminateProcess and there is no signal to send. The monitor only adds
      // restart on crash (off here), panic reporting to Syncthing's servers,
      // and stdout capture for it; the inner process handles its own signals.
      environment: {'STGUIAPIKEY': _apiKey!, 'STMONITORED': 'yes'},
    );
    _process = process;
    // Nothing else notices a process that dies while starting: without this,
    // a port lost to another program (see [start]) left _waitHealthy polling
    // a dead port for its whole 20 s and then blaming a timeout.
    process.exitCode.then((_) {
      _startupExited = true;
      if (identical(_process, process)) _process = null;
    });

    // Forward the subprocess's own log output for visibility while
    // debugging — Syncthing already prefixes/timestamps its own lines.
    process.stdout.transform(utf8.decoder).listen((chunk) {
      _forwardLog(stdout, chunk);
    });
    process.stderr.transform(utf8.decoder).listen((chunk) {
      _forwardLog(stderr, chunk);
    });

    try {
      _checkWanted();
      await _waitHealthy();
      _deviceId = await _fetchDeviceId();
      _checkWanted();
    } catch (e) {
      await _stopProcess();
      rethrow;
    }
  }

  /// Writing to a window app's stdout/stderr can throw when there is no
  /// console at all (a release build on Windows): the subprocess's log is for
  /// debugging and must never be what takes the app down.
  static void _forwardLog(IOSink sink, String chunk) {
    try {
      sink.write('[syncthing] $chunk');
    } catch (_) {
      // No console attached — nothing to forward to.
    }
  }

  void _checkWanted() {
    if (_stopRequested) {
      throw SyncthingEngineException('o Syncthing local foi parado');
    }
  }

  /// Also stops one that is still starting, and returns only once nothing
  /// of it is left.
  Future<void> stop() async {
    _stopRequested = true;
    await _stopProcess();
    try {
      await _starting;
    } catch (_) {
      // Whoever asked for the start hears about it.
    }
  }

  Future<void> _stopProcess() async {
    final process = _process;
    final apiKey = _apiKey;
    final port = _port;
    _process = null;
    if (process == null) return;
    // The graceful way, and the same one on every system: ask over the local
    // REST API this class already talks to. The process closes its database
    // and lets go of the home directory's lock before leaving.
    //
    // It matters most on Windows, where there is no SIGINT for a process
    // without a console, so the only fallback is a kill — which used to take
    // down the monitor and leave the real instance holding the lock, the
    // failure that once cost the server ≈15k "Failed to acquire lock". With
    // STMONITORED there is no monitor in the way, but asking first is still
    // the clean exit.
    if (apiKey != null && port != null) {
      try {
        await http
            .post(
              Uri.parse('http://127.0.0.1:$port/rest/system/shutdown'),
              headers: {'X-API-Key': apiKey},
            )
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        // Still starting up, or wedged: the signal/kill below settles it.
      }
    }
    // Still the quick path on Linux/macOS (and it covers a process whose API
    // never came up); Windows has no signal to send.
    if (!Platform.isWindows) process.kill(ProcessSignal.sigint);
    await process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        // One process (STMONITORED above), so this reaches the real instance —
        // no tree to walk, and on Windows no taskkill /T that used to be the
        // only way past the monitor.
        process.kill(ProcessSignal.sigkill);
        return process.exitCode;
      },
    );
  }

  Map<String, String> get _authHeaders => {'X-API-Key': _apiKey!};

  Future<void> _waitHealthy() async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(deadline)) {
      if (_startupExited) {
        throw SyncthingEngineException(
          'o Syncthing local saiu durante o início (porta $_port)',
        );
      }
      try {
        final resp = await http
            .get(Uri.parse('$baseUrl/rest/noauth/health'))
            .timeout(const Duration(seconds: 2));
        if (resp.statusCode == 200) return;
      } catch (_) {
        // not up yet — keep polling until the deadline.
      }
      await Future.delayed(const Duration(milliseconds: 200));
    }
    throw SyncthingEngineException('o Syncthing local não respondeu a tempo');
  }

  Future<String> _fetchDeviceId() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/system/status'),
      headers: _authHeaders,
    );
    if (resp.statusCode != 200) {
      throw SyncthingEngineException(
        'não foi possível ler o Device ID local (${resp.statusCode})',
      );
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final id = json['myID'] as String?;
    if (id == null || id.isEmpty) {
      throw SyncthingEngineException('Device ID local veio vazio');
    }
    return id;
  }

  /// Registers deviceId (the SERVER's Syncthing device ID) as a known peer
  /// of this local engine, so folders can be shared with it.
  Future<void> addDevice({required String deviceId, required String name}) =>
      _postJson('/rest/config/devices', {'deviceID': deviceId, 'name': name});

  /// Points an already-known device at [addresses] (Syncthing's own
  /// "dynamic" means "find it by discovery"). Without a real address the
  /// two sides depend on local broadcast, the public discovery servers or
  /// a public relay to meet — none of which crosses a NAT on its own.
  ///
  /// PATCH, never PUT: a PUT here starts from the default device and
  /// would wipe every other field of this one.
  Future<void> setDeviceAddresses(String deviceId, List<String> addresses) =>
      _patchJson('/rest/config/devices/$deviceId', {'addresses': addresses});

  /// Whether [deviceId] is connected right now.
  Future<bool> isConnected(String deviceId) async {
    final resp = await http
        .get(
          Uri.parse('$baseUrl/rest/system/connections'),
          headers: _authHeaders,
        )
        .timeout(const Duration(seconds: 5));
    if (resp.statusCode != 200) {
      throw Exception('syncthing connections: ${resp.statusCode}');
    }
    final all = (jsonDecode(resp.body) as Map)['connections'] as Map?;
    return (all?[deviceId] as Map?)?['connected'] == true;
  }

  /// Settles this computer's Syncthing network: a free port instead of a
  /// fixed one, and no third-party infrastructure.
  ///
  /// The port matters because Syncthing's default is 22000 for everyone,
  /// and this app is not the only Syncthing a person may have — a plain
  /// Syncthing install on the same machine takes 22000 first and ours then
  /// fails to listen (three of them were fighting over it on the
  /// development machine). Port 0 lets the operating system hand out a
  /// free one; nothing here depends on the number, because this side
  /// always dials the server (sync_coordinator's setDeviceAddresses) and
  /// local discovery announces whatever port it ended up with.
  ///
  /// Global discovery and the public relays go off for the same reason
  /// they do on the server: with the server's address known, they are no
  /// longer how the two meet, only a way for this device's ID, its
  /// addresses and — over a relay — the file data itself to travel
  /// through machines neither side runs. Crash and usage reports to the
  /// Syncthing project go off too. Local discovery stays on: a LAN
  /// broadcast involving nobody else, and the fallback when the server's
  /// published address is not the one that works on this network.
  ///
  /// PATCH, never PUT: Syncthing's PUT for this resource starts from
  /// defaults and would reset every option not named here.
  Future<void> applyPrivateNetworking() => _patchJson('/rest/config/options', {
    'listenAddresses': ['tcp://0.0.0.0:0', 'quic://0.0.0.0:0'],
    'globalAnnounceEnabled': false,
    'relaysEnabled': false,
    // Also what switches off STUN, which asks third-party servers for
    // this machine's external address (IsStunDisabled).
    'natEnabled': false,
    'crashReportingEnabled': false,
    // -1 is "declined", where 0 means "not asked yet" and keeps
    // Syncthing's own GUI prompting.
    'urAccepted': -1,
    // Syncthing's default is 20 s between dials; a proxy on the way may
    // cut a connection at any time, so come back sooner (5 is its floor).
    'reconnectionIntervalS': 5,
  });

  /// Seconds the folder watcher gathers changes before reporting them.
  /// Syncthing's default (10) made a file deleted here take 10-15 s to
  /// reach the server; at 2 a change goes in a second or three, while a
  /// file being written continuously is still grouped (up to 12 s).
  static const watcherDelayS = 2;

  /// Registers a local folder, shared with the given (server) device IDs.
  /// [localPath] is a real, absolute path on this machine's filesystem —
  /// the folder the user picked to sync.
  Future<void> addFolder({
    required String id,
    required String label,
    required String localPath,
    required String syncthingType,
    required List<String> deviceIds,
  }) => _postJson('/rest/config/folders', {
    'id': id,
    'label': label,
    'path': localPath,
    'type': syncthingType,
    'devices': deviceIds.map((d) => {'deviceID': d}).toList(),
    'fsWatcherDelayS': watcherDelayS,
  });

  /// Brings folders registered before [watcherDelayS] existed to it — run
  /// once each time the engine starts. Best-effort per folder.
  Future<void> tuneFolderWatchers() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/config/folders'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) return;
    for (final f in jsonDecode(resp.body) as List<dynamic>) {
      final folder = f as Map<String, dynamic>;
      if ((folder['fsWatcherDelayS'] as num?) == watcherDelayS) continue;
      try {
        await _patchJson('/rest/config/folders/${folder['id']}', {
          'fsWatcherDelayS': watcherDelayS,
        });
      } catch (_) {
        // The default delay still syncs, only slower.
      }
    }
  }

  Future<void> removeFolder(String id) => _delete('/rest/config/folders/$id');

  /// How complete a device's copy of [folderId] is, from THIS (local)
  /// engine's own point of view. [device] omitted asks about the local
  /// device itself (see third_party/syncthing/lib/api/api.go getDBCompletion) — real
  /// byte-level progress while this device is RECEIVING. Pass a peer's
  /// device ID (e.g. the server's) to ask "how complete is THEIR copy,
  /// according to the remote index I already have from them" instead —
  /// the number that actually moves while this device is SENDING, since
  /// the local device's own completion is trivially 100% the whole time
  /// it already holds the data it's uploading.
  Future<FolderCompletion> folderCompletion(
    String folderId, {
    String? device,
  }) async {
    final query = device == null
        ? 'folder=$folderId'
        : 'folder=$folderId&device=$device';
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/db/completion?$query'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'GET /rest/db/completion falhou (${resp.statusCode}): ${resp.body}',
      );
    }
    return FolderCompletion.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// This computer's own view of [folderId]: how many files it failed to
  /// sync here and how many items it still needs (`GET /rest/db/status`).
  /// The server's status says nothing about failures on this side.
  Future<({int errors, int needItems, String state, String error})>
  localFolderStatus(String folderId) async {
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/db/status?folder=$folderId'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'GET /rest/db/status falhou (${resp.statusCode})',
      );
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    return (
      errors: (json['errors'] as num?)?.toInt() ?? 0,
      needItems: (json['needTotalItems'] as num?)?.toInt() ?? 0,
      // "error" (with [error] saying why) when the whole folder stopped
      // here — e.g. its .stfolder marker vanished with an unmounted disk.
      state: json['state'] as String? ?? '',
      error: json['error'] as String? ?? '',
    );
  }

  /// This computer's own ignore rules for [folderId] (its `.stignore`,
  /// `GET /rest/db/ignores`) — separate from the server's "Itens
  /// ignorados", which never reach this engine. Used for "Não baixar neste
  /// computador" (a subfolder kept only on the server and other devices).
  Future<List<String>> localIgnores(String folderId) async {
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/db/ignores?folder=$folderId'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'GET /rest/db/ignores falhou (${resp.statusCode})',
      );
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    return (json['ignore'] as List<dynamic>?)?.cast<String>() ?? const [];
  }

  /// Replaces this computer's ignore rules for [folderId] (`POST
  /// /rest/db/ignores`). In effect at once: a path ignored here is neither
  /// downloaded nor uploaded, and deleting its local copy is not sent to
  /// the server (Syncthing marks it ignored, not deleted).
  Future<void> setLocalIgnores(String folderId, List<String> patterns) =>
      _postJson('/rest/db/ignores?folder=$folderId', {'ignore': patterns});

  /// Every file the folder holds anywhere (the global index, `GET
  /// /rest/db/browse`) — also the ones ignored here, which is how files
  /// kept only on the server are listed without downloading them. Keyed by
  /// path relative to the folder ("Docs/a.pdf"); directories left out.
  Future<Map<String, GlobalFile>> globalFiles(String folderId) async {
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/db/browse?folder=$folderId'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'GET /rest/db/browse falhou (${resp.statusCode})',
      );
    }
    final out = <String, GlobalFile>{};
    void walk(List<dynamic> entries, String prefix) {
      for (final e in entries) {
        final entry = e as Map<String, dynamic>;
        final path = '$prefix${entry['name']}';
        final type = entry['type'] as String? ?? '';
        if (type.contains('DIRECTORY')) {
          walk((entry['children'] as List<dynamic>?) ?? const [], '$path/');
        } else if (type.contains('FILE')) {
          out[path] = GlobalFile(
            size: (entry['size'] as num?)?.toInt() ?? 0,
            modified:
                DateTime.tryParse(entry['modTime'] as String? ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
          );
        }
      }
    }

    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    if (body is List) walk(body, '');
    return out;
  }

  /// Whether this computer's copy of [path] (relative to the folder) is
  /// the newest one AND the server ([serverDeviceId]) already has it — the
  /// only case where deleting it here loses nothing (`GET /rest/db/file`).
  Future<bool> isSafelyOnServer(
    String folderId,
    String path, {
    required String serverDeviceId,
  }) async {
    final resp = await http.get(
      Uri.parse(
        '$baseUrl/rest/db/file?folder=$folderId'
        '&file=${Uri.encodeQueryComponent(path)}',
      ),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) return false;
    final json =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    final local = json['local'] as Map<String, dynamic>?;
    final global = json['global'] as Map<String, dynamic>?;
    if (local == null || global == null) return false;
    if (local['ignored'] == true || local['deleted'] == true) return false;
    if (local['blocksHash'] == null ||
        local['blocksHash'] != global['blocksHash']) {
      return false;
    }
    final available = (json['availability'] as List<dynamic>? ?? const []).map(
      (a) => (a as Map<String, dynamic>)['id'] as String?,
    );
    return available.contains(serverDeviceId);
  }

  /// Whether this engine already treats [path] as ignored here — after new
  /// rules, before deleting the local copy (only then it is not sent to
  /// the server as a deletion).
  Future<bool> isIgnoredHere(String folderId, String path) async {
    final resp = await http.get(
      Uri.parse(
        '$baseUrl/rest/db/file?folder=$folderId'
        '&file=${Uri.encodeQueryComponent(path)}',
      ),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) return false;
    final json =
        jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    return (json['local'] as Map<String, dynamic>?)?['ignored'] == true;
  }

  /// Asks this engine to re-check [folderId] now (`POST /rest/db/scan`).
  /// A folder stopped because its marker vanished only retries on a
  /// growing backoff (minutes) once the disk is back; this resumes it at
  /// once — the same nudge the server's disk monitor gives its folders.
  Future<void> rescanFolder(String folderId) async {
    final resp = await http.post(
      Uri.parse('$baseUrl/rest/db/scan?folder=$folderId'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'POST /rest/db/scan falhou (${resp.statusCode})',
      );
    }
  }

  /// Files this computer failed to sync in [folderId] and why
  /// (`GET /rest/folder/errors`), as (path, error) pairs.
  Future<List<({String path, String error})>> localFolderErrors(
    String folderId,
  ) async {
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/folder/errors?folder=$folderId'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'GET /rest/folder/errors falhou (${resp.statusCode})',
      );
    }
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    return [
      for (final e in (json['errors'] as List<dynamic>?) ?? const [])
        (
          path: (e as Map<String, dynamic>)['path'] as String,
          error: e['error'] as String,
        ),
    ];
  }

  /// Where each folder lives on THIS computer, keyed by folder ID — the
  /// local half of a synced folder, which the server never knows about
  /// (`GET /rest/config/folders`).
  Future<Map<String, String>> folderPaths() async {
    final resp = await http.get(
      Uri.parse('$baseUrl/rest/config/folders'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'GET /rest/config/folders falhou (${resp.statusCode})',
      );
    }
    return {
      for (final f in jsonDecode(resp.body) as List<dynamic>)
        (f as Map<String, dynamic>)['id'] as String: f['path'] as String,
    };
  }

  /// This engine's own events (`GET /rest/events`, long-polled), filtered
  /// to [types] — e.g. ItemFinished for files THIS computer received, which
  /// the server's event feed never sees (there it is the sender). Raw JSON
  /// maps, same shape the server relays. Ends once [stop] is called; a
  /// failed poll (or a process that died and came back) is retried after a short pause rather than ending the
  /// stream.
  Stream<Map<String, dynamic>> events({
    List<String> types = const ['ItemFinished'],
  }) async* {
    var since = 0;
    var run = _runs;
    while (_runs > 0 && !_stopRequested) {
      try {
        // A new process numbers its events from 1 again.
        if (run != _runs) {
          run = _runs;
          since = 0;
        }
        final resp = await http.get(
          Uri.parse(
            '$baseUrl/rest/events?since=$since&timeout=60'
            '&events=${types.join(',')}',
          ),
          headers: _authHeaders,
        );
        if (resp.statusCode >= 300) {
          throw SyncthingEngineException(
            'GET /rest/events falhou (${resp.statusCode})',
          );
        }
        for (final e in jsonDecode(resp.body) as List<dynamic>) {
          final event = e as Map<String, dynamic>;
          since = max(since, (event['id'] as num).toInt());
          yield event;
        }
      } catch (_) {
        if (_stopRequested) return;
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  Future<void> _postJson(String path, Map<String, dynamic> body) async {
    final resp = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: {..._authHeaders, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'POST $path falhou (${resp.statusCode}): ${resp.body}',
      );
    }
  }

  Future<void> _patchJson(String path, Map<String, dynamic> body) async {
    final resp = await http.patch(
      Uri.parse('$baseUrl$path'),
      headers: {..._authHeaders, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (resp.statusCode >= 300) {
      throw SyncthingEngineException(
        'PATCH $path falhou (${resp.statusCode}): ${resp.body}',
      );
    }
  }

  Future<void> _delete(String path) async {
    final resp = await http.delete(
      Uri.parse('$baseUrl$path'),
      headers: _authHeaders,
    );
    if (resp.statusCode >= 300 && resp.statusCode != 404) {
      throw SyncthingEngineException(
        'DELETE $path falhou (${resp.statusCode}): ${resp.body}',
      );
    }
  }

  /// Hands out the API port. A test replaces it with one that returns a port
  /// it is holding, which is the lost-port race of [start] without a real
  /// race to wait for. Never set in app code.
  static Future<int> Function()? debugPortPicker;

  static Future<int> _findFreePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  static String _randomApiKey() {
    final rand = Random.secure();
    return List.generate(32, (_) => rand.nextInt(16).toRadixString(16)).join();
  }
}
