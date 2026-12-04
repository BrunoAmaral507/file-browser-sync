import 'dart:async';
import 'dart:io';

import 'api_client.dart';
import 'models/sync_models.dart';
import 'sync_events_client.dart';

/// Wraps /api/sync/* — mirrors server/http/sync_handlers.go exactly.
/// Syncthing's own vocabulary (Device ID, Folder ID) never appears here,
/// same invariant the backend enforces.
class SyncApi {
  SyncApi(this._client);

  final LvApiClient _client;
  SyncEventsClient? _eventsClient;

  /// The server this talks to, as the user typed it — [serverDevice]
  /// builds the sync address from the same host.
  String get baseUrl => _client.baseUrl;

  /// The user's folders; with [includeShared], also the synced folders
  /// others shared with them (`LvSyncFolder.isShared`).
  Future<List<LvSyncFolder>> listFolders({bool includeShared = false}) async {
    final json = await _client.getJson(
      '/api/sync/folders',
      query: includeShared ? const {'include': 'shared'} : null,
    ) as List<dynamic>;
    return json
        .map((e) => LvSyncFolder.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<LvSyncFolder> createFolder({
    required String path,
    required LvSyncMode mode,
    String label = '',
  }) async {
    final json = await _client.postJson(
      '/api/sync/folders',
      body: {'label': label, 'path': path, 'mode': mode.wireValue},
    );
    return LvSyncFolder.fromJson(json as Map<String, dynamic>);
  }

  /// "Sincronizar" on a folder shared with me (grant [grantId]): it
  /// becomes its owner's synced folder, shared with my devices. 409 when it
  /// is inside another synced folder of the owner's.
  Future<LvSyncFolder> startSharedSync(int grantId) async {
    final json = await _client.postJson('/api/shared/$grantId/sync');
    return LvSyncFolder.fromJson(json as Map<String, dynamic>);
  }

  Future<LvSyncFolder> getFolder(String id) async {
    final json = await _client.getJson('/api/sync/folders/$id');
    return LvSyncFolder.fromJson(json as Map<String, dynamic>);
  }

  Future<void> deleteFolder(String id, {bool deleteFiles = false}) =>
      _client.deleteJson(
        '/api/sync/folders/$id',
        query: {'apagarArquivos': deleteFiles.toString()},
      );

  Future<LvSyncFolder> setFolderPaused(String id, bool paused) async {
    final action = paused ? 'pause' : 'resume';
    final json = await _client.postJson('/api/sync/folders/$id/$action');
    return LvSyncFolder.fromJson(json as Map<String, dynamic>);
  }

  /// Syncthing's own current state for a folder ("idle", "scanning",
  /// "syncing", "scan-waiting", "sync-waiting", "sync-preparing" or
  /// "error"). Meant to be fetched once when a client starts watching a
  /// folder (opening the folder list, (re)connecting to watchEvents()), so
  /// an already-idle folder shows as such immediately instead of showing an
  /// unknown/placeholder status until its next real state transition
  /// happens to fire a StateChanged event — Syncthing only emits that on a
  /// transition, never as a snapshot on demand.
  ///
  /// Besides the state, the server reports when Syncthing last checked and
  /// changed the folder, how much is still pending and whether its disk is
  /// gone — see [LvFolderStatus].
  Future<LvFolderStatus> folderStatus(String folderId) async {
    final json = await _client.getJson(
      '/api/sync/folders/$folderId/status',
    ) as Map<String, dynamic>;
    return LvFolderStatus.fromJson(json);
  }

  /// This user's recent sync actions, newest first (the server's audit
  /// log). Admin-wide history stays on the web.
  Future<List<LvAuditEntry>> listAudit({int limit = 100}) async {
    final json = await _client.getJson(
      '/api/sync/audit',
      query: {'limit': '$limit'},
    ) as List<dynamic>;
    return json
        .map((e) => LvAuditEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// The specific files Syncthing currently reports as failed to sync
  /// within a folder — a folder's overall [folderStatus] can be "error"
  /// with no further detail; this is what explains which files and why.
  Future<List<LvFileError>> folderErrors(String folderId) async {
    final json = await _client.getJson(
      '/api/sync/folders/$folderId/errors',
    ) as List<dynamic>;
    return json
        .map((e) => LvFileError.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<String>> listConflicts(String folderId) async {
    final json = await _client.getJson(
      '/api/sync/folders/$folderId/conflicts',
    ) as List<dynamic>;
    return json.cast<String>();
  }

  Future<void> resolveConflict(
    String folderId, {
    required String path,
    required LvConflictAction action,
  }) => _client.postJson(
    '/api/sync/folders/$folderId/conflicts/resolve',
    body: {'path': path, 'action': action.wireValue},
  );

  /// Keyed by path relative to the folder root — empty until at least one
  /// file has changed since the folder's versioning was enabled.
  /// The signed-in user's retention policy and what their old versions use.
  Future<LvVersionUsage> retention() async {
    final json =
        await _client.getJson('/api/sync/retention') as Map<String, dynamic>;
    return LvVersionUsage.fromJson(json);
  }

  Future<Map<String, List<LvFileVersion>>> listVersions(String folderId) async {
    final json = await _client.getJson(
      '/api/sync/folders/$folderId/versions',
    ) as Map<String, dynamic>;
    return json.map(
      (path, versions) => MapEntry(
        path,
        (versions as List<dynamic>)
            .map((v) => LvFileVersion.fromJson(v as Map<String, dynamic>))
            .toList(),
      ),
    );
  }

  Future<void> restoreVersion(
    String folderId, {
    required String path,
    required DateTime versionTime,
  }) => _client.postJson(
    '/api/sync/folders/$folderId/versions/restore',
    body: {'path': path, 'versionTime': versionTime.toUtc().toIso8601String()},
  );

  /// Deleted files still kept among old versions — the Lixeira.
  Future<List<LvTrashItem>> listTrash() async {
    final json = await _client.getJson('/api/sync/trash') as List<dynamic>;
    return json
        .map((e) => LvTrashItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Permanently deletes every kept version of [path] in [folderId].
  Future<void> purgeVersions(String folderId, {required String path}) =>
      _client.deleteJson(
        '/api/sync/folders/$folderId/versions',
        query: {'path': path},
      );

  /// Permanently deletes everything in the Lixeira; returns how many files.
  Future<int> emptyTrash() async {
    final json = await _client.postJson(
      '/api/sync/trash/empty',
    ) as Map<String, dynamic>?;
    return (json?['files'] as num?)?.toInt() ?? 0;
  }

  /// Space used against the quota (or the disk, for a user without one).
  Future<LvDiskUsage> usage() async {
    final json = await _client.getJson('/api/usage/') as Map<String, dynamic>;
    return LvDiskUsage.fromJson(json);
  }

  /// A shared, reconnecting stream of the server's Syncthing events, scoped
  /// to folders this user owns (see server/http/sync_handlers.go
  /// syncEventsHandler). Calling this more than once returns the same
  /// stream rather than opening a second connection.
  Stream<LvSyncEvent> watchEvents() =>
      (_eventsClient ??= SyncEventsClient(_client)).connect();

  void closeEventsWatch() => _eventsClient?.close();

  Future<List<LvDeviceLink>> listDevices() async {
    final json = await _client.getJson('/api/sync/devices') as List<dynamic>;
    return json
        .map((e) => LvDeviceLink.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> revokeDevice(String id) =>
      _client.deleteJson('/api/sync/devices/$id');

  /// Called by the logged-in user's own client to authorize a new device.
  Future<LvPairingCode> issuePairingCode() async {
    final json = await _client.postJson('/api/sync/devices/pairing-code');
    return LvPairingCode.fromJson(json as Map<String, dynamic>);
  }

  /// Called by the NEW device itself (no session needed — the code is what
  /// authorizes it), presenting its own real Syncthing device ID.
  Future<LvDeviceLink> pairDevice({
    required String code,
    required String deviceId,
    required String name,
    required String platform,
  }) async {
    final json = await _client.postJson(
      '/api/sync/devices/pair',
      body: {
        'code': code,
        'deviceId': deviceId,
        'name': name,
        'platform': platform,
      },
    );
    return LvDeviceLink.fromJson(json as Map<String, dynamic>);
  }

  /// Syncthing's own `.stignore` patterns for this folder — one glob per
  /// line in the UI, same format Syncthing itself uses (see
  /// server/http/sync_handlers.go syncFolderIgnoresHandler).
  Future<List<String>> listIgnorePatterns(String folderId) async {
    final json = await _client.getJson(
      '/api/sync/folders/$folderId/ignores',
    ) as Map<String, dynamic>;
    return (json['patterns'] as List<dynamic>?)?.cast<String>() ?? const [];
  }

  Future<void> setIgnorePatterns(String folderId, List<String> patterns) =>
      _client.putJson(
        '/api/sync/folders/$folderId/ignores',
        body: {'patterns': patterns},
      );

  /// A folder's real, on-disk directory structure, marking which entries
  /// its current ignore patterns are excluding right now — a read-only
  /// complement to [listIgnorePatterns]/[setIgnorePatterns] (GET
  /// /api/sync/folders/{id}/tree).
  Future<LvSyncTreeNode> folderTree(String folderId) async {
    final json = await _client.getJson('/api/sync/folders/$folderId/tree');
    return LvSyncTreeNode.fromJson(json as Map<String, dynamic>);
  }

  /// What this device needs to reach the server's Syncthing: its device ID
  /// and the address to dial it at — the host the API is already answering
  /// on, with the port the server reports. ([engineStatus] has both too,
  /// but is admin-only, so a non-admin user's app could never start.)
  ///
  /// The address is what keeps a pairing working through NAT: a device
  /// added without one is "dynamic", and then only local broadcast, the
  /// public discovery servers or a public relay can bring the two sides
  /// together. Empty when the server does not report a port (one older
  /// than this field), and the caller falls back to that old behaviour.
  ///
  /// When the server reports a `syncAddress`, that is the one dialled: the
  /// host of the API is only a good guess, and it is wrong whenever
  /// something in front of the API speaks HTTP and nothing else — behind a
  /// CDN or an HTTP-only tunnel that name resolves to the proxy, which has
  /// no Syncthing. See settings.Server.SyncAddress on the server.
  Future<({String deviceId, String syncAddress, bool tunnel})>
  serverDevice() async {
    final json = await _client.getJson(
      '/api/sync/server-device',
    ) as Map<String, dynamic>;
    final tunnel = json['tunnel'] == true;
    final told = (json['syncAddress'] as String?)?.trim() ?? '';
    final port = (json['syncPort'] as num?)?.toInt() ?? 0;
    if (told.isNotEmpty) {
      return (
        deviceId: json['deviceId'] as String? ?? '',
        syncAddress: told,
        tunnel: tunnel,
      );
    }
    var host = Uri.parse(baseUrl).host;
    // A literal IPv6 host comes back bare, and "tcp://::1:22000" is not an
    // address — Syncthing would reject the whole device.
    if (host.contains(':')) {
      host = '[$host]';
    }
    return (
      deviceId: json['deviceId'] as String? ?? '',
      syncAddress: port > 0 && host.isNotEmpty ? 'tcp://$host:$port' : '',
      tunnel: tunnel,
    );
  }

  /// One connection to the server's Syncthing through the API's own address
  /// (a raw byte stream in binary frames); only when [serverDevice] says the
  /// server has it.
  Future<WebSocket> openTunnel() async {
    final connecting = WebSocket.connect(
      _client.wsUri('/api/sync/tunnel').toString(),
      headers: {'X-Auth': _client.token ?? ''},
      // Syncthing's bytes are already encrypted: nothing to compress.
      compression: CompressionOptions.compressionOff,
    );
    final ws = await connecting.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        // Arriving late, nobody would own it.
        unawaited(connecting.then((w) => w.close(), onError: (_) {}));
        throw TimeoutException('sync tunnel');
      },
    );
    // Proxies cut a WebSocket that stays silent (Cloudflare: 100 s).
    ws.pingInterval = const Duration(seconds: 30);
    return ws;
  }

  Future<LvEngineStatus> engineStatus() async {
    final json = await _client.getJson('/api/sync/engine/status');
    return LvEngineStatus.fromJson(json as Map<String, dynamic>);
  }

  Future<void> restartEngine() => _client.postJson('/api/sync/engine/restart');
}
