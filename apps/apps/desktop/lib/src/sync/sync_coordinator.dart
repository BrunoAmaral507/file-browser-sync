import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_sync_engine/lv_sync_engine.dart';

import 'folders_here.dart';
import 'on_demand_service.dart';
import 'sync_route.dart';
import 'sync_tunnel.dart';
import 'transfer_progress.dart';
import '../l10n/l10n.dart';

/// Derives a stable, filesystem-safe suffix for [SyncCoordinator.homeDir]
/// from a server address — so logging into a different server gets its own
/// local Syncthing home/config/pairing-marker instead of reusing the last
/// one. Without this, `ensureReady()`'s ".fbsync-paired-with-server" marker
/// from server A survives a login to server B: `ensureReady` sees the
/// marker and skips pairing, but the local engine never called `addDevice`
/// for B's real device ID — any folder created after that is shared with a
/// device the local Syncthing doesn't know, and sync fails silently.
/// sha256 (not `String.hashCode`, which Dart only guarantees stable within
/// one isolate run, not across app versions) so an existing pairing keeps
/// working across app upgrades.
String homeDirSuffixForServer(String serverUrl) {
  final normalized = serverUrl.trim().toLowerCase();
  return sha256.convert(utf8.encode(normalized)).toString().substring(0, 16);
}

/// The directory with [username]'s own Syncthing state for [serverUrl].
///
/// One per account: with one per server, a second person signing in on the
/// same computer found it "already paired" (as the first), never synced, and
/// had the first one's folders unlinked as leftovers. Whoever signs in first
/// keeps the directory from before, so nobody pairs again.
String homeDirForAccount(String base, String serverUrl, String username) {
  final server = homeDirSuffixForServer(serverUrl);
  final account = sha256
      .convert(utf8.encode('$server\n$username'))
      .toString()
      .substring(0, 16);
  final shared = '$base/syncthing-$server';
  final owner = File('$shared/.fbsync-account');
  if (!owner.existsSync()) {
    owner
      ..createSync(recursive: true)
      ..writeAsStringSync(account);
    return shared;
  }
  return owner.readAsStringSync().trim() == account
      ? shared
      : '$shared-$account';
}

/// The chosen local folder is, holds or is inside one that already syncs.
class LocalFolderInUse implements Exception {
  const LocalFolderInUse(this.path);
  final String path;

  @override
  String toString() => appStrings.syncFoldersLocalInUse(path);
}

/// Bridges the remote sync API (SyncApi, talking to the server) and this
/// device's own local Syncthing engine — the orchestration a desktop app
/// specifically needs (a future mobile app would have a different
/// coordinator built around ApiPollingEngine instead, so this lives in the
/// app, not in a shared package).
///
/// homeDir is injected rather than resolved internally (e.g. via
/// path_provider) so this class has no Flutter plugin dependency and can be
/// exercised by a plain `dart test` against a real backend + real local
/// Syncthing — see test/sync_coordinator_test.dart.
class SyncCoordinator {
  SyncCoordinator({
    required this.syncApi,
    required this.syncthingBinaryPath,
    required this.homeDir,
    this.filesApi,
    this.deviceName = 'Desktop',
    this.platformName = 'linux',
  });

  final SyncApi syncApi;

  /// Path to the Syncthing binary bundled with this app. For local dev this
  /// points at the monorepo's own build (scripts/build-syncthing.sh) — real
  /// packaging (Fase 6) bundles it inside the installer instead.
  final String syncthingBinaryPath;

  /// Directory for the local engine's own config/keys/index database, plus
  /// the "already paired" marker this class writes.
  final String homeDir;

  final String deviceName;
  final String platformName;

  /// For "Só baixar o que eu abrir": a placeholder deleted or moved here
  /// is deleted or moved on the server through the files API. Null (tests
  /// that never use that mode): the mode is off.
  final FilesApi? filesApi;

  SyncthingLocalEngine? _engine;

  /// Still starting: [dispose] has to reach it too, or closing the app (or
  /// signing out) while it opens left a Syncthing behind holding [homeDir],
  /// and the next start failed.
  SyncthingLocalEngine? _starting;
  bool _disposed = false;
  Timer? _watchdog;

  /// Each transferring folder's progress, by stFolderId. Here and not in the
  /// Sync screen: the screen is rebuilt every time the tab is opened, and
  /// the bar went back to 0 after a visit to another tab.
  /// shortcut: nothing samples while the tab is closed, so a batch that ends
  /// and another that starts in that time can share one entry; poll here if
  /// that ever shows.
  final Map<String, TransferProgress> transferProgress = {};
  OnDemandService? _onDemand;
  SyncTunnel? _tunnel;
  SyncRoute? _route;
  Timer? _routeTimer;

  /// "Só baixar o que eu abrir" for this computer's folders — running from
  /// [ensureReady] on, with or without the window.
  OnDemandService? get onDemand => _onDemand;
  String? _serverDeviceId;
  Future<void>? _ensureReadyInFlight;

  SyncthingLocalEngine get engine =>
      _engine ?? (throw StateError('call ensureReady() first'));

  /// The server's own Syncthing device ID, learned during [ensureReady] —
  /// needed to ask the LOCAL engine "how complete is the SERVER's copy of
  /// this folder" (peer completion), the number that actually moves during
  /// an upload — see SyncFoldersScreen._pollCompletion for why local
  /// completion alone isn't enough.
  String? get serverDeviceId => _serverDeviceId;

  /// Renamed from `.levia-paired-with-server`: an install from before the
  /// rename is already paired, so the old marker still counts and the app
  /// does not pair a second time.
  File get _pairedMarkerFile {
    final legacy = File('$homeDir/.levia-paired-with-server');
    return legacy.existsSync()
        ? legacy
        : File('$homeDir/.fbsync-paired-with-server');
  }

  /// The opaque DeviceLink id the server gave this install when it paired,
  /// written into the marker — the only way the app can point at its own
  /// row in the devices list, since the real Device ID is never sent back
  /// (see thisDeviceLinkId). Null for an install paired before this was
  /// kept, whose marker is empty.
  String? get pairedDeviceLinkId => _markerLines()?.elementAtOrNull(0);

  /// The marker: line 1 the DeviceLink id, line 2 the server's own Device ID
  /// at pairing time (absent in markers written before 1.0.4). Null when
  /// there is no marker; empty lines read as absent.
  List<String?>? _markerLines() {
    final marker = _pairedMarkerFile;
    if (!marker.existsSync()) return null;
    try {
      return marker
          .readAsLinesSync()
          .map((l) => l.trim().isEmpty ? null : l.trim())
          .toList();
    } on FileSystemException {
      return const [];
    }
  }

  /// Whether this install still has to pair with [serverDeviceId]. The
  /// marker alone used to answer it, so after the server was reinstalled
  /// (same address, new identity) the app never paired again: the new
  /// server rejected this computer as "unknown device" and every folder
  /// stayed on this side only, while the card said "Em dia".
  Future<bool> _needsPairing(String serverDeviceId) async {
    final lines = _markerLines();
    if (lines == null) return true;
    final pairedWith = lines.elementAtOrNull(1);
    // Same server and the record gone means it was revoked on the web:
    // pairing again on our own would undo that.
    if (pairedWith != null) return pairedWith != serverDeviceId;
    // A marker from before 1.0.4 does not say which server: ask whether
    // this install's record still exists there.
    final linkId = lines.elementAtOrNull(0);
    if (linkId == null) return false;
    final devices = await syncApi.listDevices();
    if (devices.every((d) => d.id != linkId)) return true;
    _writeMarker(linkId, serverDeviceId);
    return false;
  }

  void _writeMarker(String linkId, String serverDeviceId) {
    // Always the new name; a legacy `.levia-` marker is replaced by it.
    final legacy = File('$homeDir/.levia-paired-with-server');
    if (legacy.existsSync()) legacy.deleteSync();
    File('$homeDir/.fbsync-paired-with-server')
      ..createSync(recursive: true)
      ..writeAsStringSync('$linkId\n$serverDeviceId\n');
  }

  /// Starts the local engine (if needed) and makes sure it is paired with
  /// the server — auto-pairing needs no user interaction beyond being
  /// logged in, since the pairing code and its redemption both happen
  /// through this same authenticated session (see
  /// server/http/sync_handlers.go: the code exists for a device that
  /// ISN'T logged in yet; this one already is).
  ///
  /// Concurrent calls (e.g. SyncFoldersScreen's own ensureReady racing a
  /// createFolder from a prompt still closing) await the SAME in-flight
  /// attempt instead of each starting their own SyncthingLocalEngine — two
  /// real Syncthing processes fighting over one homeDir/port is not a
  /// recoverable state.
  Future<void> ensureReady() {
    return _ensureReadyInFlight ??= _ensureReadyOnce().whenComplete(() {
      _ensureReadyInFlight = null;
    });
  }

  void _checkOpen() {
    if (_disposed) throw StateError('sync coordinator already closed');
  }

  Future<void> _ensureReadyOnce() async {
    _checkOpen();
    if (_engine == null) {
      final engine = SyncthingLocalEngine(
        binaryPath: syncthingBinaryPath,
        homeDir: homeDir,
      );
      _starting = engine;
      await engine.start();
      _checkOpen();
      _engine = engine;
      // A Syncthing that dies on its own stayed dead until the app was
      // opened again, with nothing syncing meanwhile.
      _watchdog = Timer.periodic(const Duration(minutes: 1), (_) {
        if (!engine.isRunning) engine.start().catchError((_) {});
      });
      // A free port instead of Syncthing's fixed 22000 (which another
      // Syncthing on this machine may already hold), and no public
      // discovery or relays. Awaited, not fired off: it settles the
      // network everything below runs on. Best-effort all the same — the
      // configuration it replaces still syncs.
      try {
        await engine.applyPrivateNetworking();
      } on Exception {
        // Keeps whatever this engine's home directory was configured with.
      }
      // Folders registered by an older version keep Syncthing's 10 s
      // watcher delay — a delete here took that long to reach the server.
      unawaited(engine.tuneFolderWatchers().catchError((_) {}));
    }

    // Not engineStatus(): that one is admin-only, and with it a regular
    // user's app could never start syncing.
    final server = await syncApi.serverDevice();
    _checkOpen();
    final serverDeviceId = server.deviceId;
    if (serverDeviceId.isEmpty) {
      throw StateError(appStrings.syncServerNoDeviceId);
    }
    _serverDeviceId = serverDeviceId;

    if (await _needsPairing(serverDeviceId)) {
      final code = await syncApi.issuePairingCode();
      final link = await syncApi.pairDevice(
        code: code.code,
        deviceId: _engine!.deviceId,
        name: deviceName,
        platform: platformName,
      );
      await _engine!.addDevice(deviceId: serverDeviceId, name: 'Servidor');
      // The id goes in the marker, not just the marker's existence: it is
      // what tells this install's row from another computer's with the
      // same hostname (pairedDeviceLinkId).
      _writeMarker(link.id, serverDeviceId);
    }

    // Every start, not only the first: an install paired before this
    // existed has the server registered with no address at all, and would
    // otherwise keep depending on discovery for ever. Paired but with the
    // device gone (a wiped Syncthing home) used to simply never sync —
    // add it back instead of failing the start.
    try {
      await _routeToServer(serverDeviceId, server.syncAddress, server.tunnel);
    } on Exception {
      await _engine!.addDevice(deviceId: serverDeviceId, name: 'Servidor');
      await _routeToServer(serverDeviceId, server.syncAddress, server.tunnel);
    }

    _checkOpen();
    if (_onDemand == null && filesApi != null) {
      _onDemand = OnDemandService(
        engine: _engine!,
        stateDir: '$homeDir/on-demand',
        serverDeviceId: serverDeviceId,
        serverFolders: () async => {
          // A folder shared with me has its path in my files (the
          // server resolves it), so one files API serves all.
          for (final f in await syncApi.listFolders(includeShared: true))
            f.stFolderId: (files: filesApi!, path: f.path),
        },
      )..start();
    }
    unawaited(_dropLeftovers().catchError((_) {}));
  }

  /// A folder removed on the web leaves the screen at once, but its
  /// registration stayed in the local engine for good. No file is touched.
  Future<void> _dropLeftovers() async {
    final engine = _engine!;
    // Before the server's list: one being created is on the server first.
    final local = await engine.folderPaths();
    final account = await syncApi.listFolders(includeShared: true);
    for (final id in leftoverFolders(account, local)) {
      // Its placeholders would be left meaning nothing: the person's call.
      if (_onDemand?.isOnDemand(id) ?? true) continue;
      await engine.removeFolder(id);
    }
  }

  /// Points the engine at the server, and keeps choosing the way there
  /// while the app runs (see [SyncRoute]).
  Future<void> _routeToServer(
    String deviceId,
    String direct,
    bool hasTunnel,
  ) async {
    final engine = _engine!;
    final current = _route;
    if (current != null) {
      current.direct = direct;
      await engine.setDeviceAddresses(deviceId, current.addresses);
      return;
    }
    SyncTunnel? tunnel;
    if (hasTunnel) {
      tunnel = _tunnel ??= SyncTunnel(syncApi.openTunnel);
      await tunnel.start();
    }
    final route = SyncRoute(
      direct: direct,
      tunnel: tunnel?.address,
      reachable: _answers,
      connected: () async {
        try {
          return await engine.isConnected(deviceId);
        } catch (_) {
          return null;
        }
      },
      apply: (addresses) => engine.setDeviceAddresses(deviceId, addresses),
      dropTunnel: () => tunnel?.drop(),
    );
    await route.start();
    _checkOpen();
    _route = route;
    var busy = false;
    _routeTimer = Timer.periodic(const Duration(seconds: 10), (_) async {
      if (busy) return;
      busy = true;
      try {
        await route.tick();
      } catch (_) {
        // The engine is stopping or busy; the next tick tries again.
      } finally {
        busy = false;
      }
    });
  }

  static Future<bool> _answers(String address) async {
    final uri = Uri.tryParse(address);
    if (uri == null || uri.host.isEmpty || uri.port == 0) return false;
    try {
      final socket = await Socket.connect(
        uri.host,
        uri.port,
        timeout: const Duration(seconds: 3),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Creates a folder on the server and registers a matching local folder
  /// pointing at [localPath], shared with the server. Always bidirectional
  /// locally regardless of the server-side Mode for now — see
  /// docs/roadmap.md for the one-directional-mode nuance left for later.
  Future<LvSyncFolder> createFolder({
    required String label,
    required String serverPath,
    required LvSyncMode mode,
    required String localPath,
    bool onDemand = false,
  }) async {
    await ensureReady();
    await _refuseOverlap(localPath);

    final folder = await syncApi.createFolder(
      path: serverPath,
      mode: mode,
      label: label,
    );

    // The rules go in before the engine knows the folder, so not one file
    // is downloaded ahead of them.
    if (onDemand) _onDemand?.prepareNewFolder(folder.stFolderId, localPath);

    await engine.addFolder(
      id: folder.stFolderId,
      label: label,
      localPath: localPath,
      // A folder shared with me "Pode ver": this computer only receives.
      syncthingType: folder.canEdit ? 'sendreceive' : 'receiveonly',
      deviceIds: [_serverDeviceId!],
    );

    return folder;
  }

  Future<void> _refuseOverlap(String localPath, {String? except}) async {
    final other = overlappingFolder(
      localPath,
      await engine.folderPaths(),
      except: except,
    );
    if (other != null) throw LocalFolderInUse(other);
  }

  /// Takes a folder that is ALREADY in the account — synced on another
  /// device, or made on the web — onto this computer. Nothing is created
  /// server-side: the server's Syncthing already offers every folder of the
  /// owner to every paired device (sync.Service.PairDevice/CreateFolder)
  /// and every shared one to the guests' devices (sharing.Manager), so all
  /// that is missing is the local half. [engine.addFolder] keys on
  /// stFolderId and is an update when the ID is known, so this is safe to
  /// repeat.
  Future<void> adoptFolder(
    LvSyncFolder folder, {
    required String localPath,
    bool onDemand = false,
  }) async {
    await ensureReady();
    await _refuseOverlap(localPath, except: folder.stFolderId);
    // The rules go in before the engine knows the folder, so not one file
    // is downloaded ahead of them.
    if (onDemand) _onDemand?.prepareNewFolder(folder.stFolderId, localPath);
    await engine.addFolder(
      id: folder.stFolderId,
      label: folder.label.isEmpty ? folder.path : folder.label,
      localPath: localPath,
      // A folder shared with me "Pode ver": this computer only receives.
      syncthingType: folder.canEdit ? 'sendreceive' : 'receiveonly',
      deviceIds: [_serverDeviceId!],
    );
  }

  /// Pauses/resumes a folder on the server. Local pause state follows the
  /// server's the next time this device's Syncthing reconciles config with
  /// it — there is no separate local pause call needed here.
  Future<LvSyncFolder> setFolderPaused(String folderId, bool paused) =>
      syncApi.setFolderPaused(folderId, paused);

  /// Stops syncing [folder] ON THIS COMPUTER ONLY: the folder stays in the
  /// account, on the server and on every other device, and the files here
  /// are left exactly where they are. It is the counterpart of
  /// [adoptFolder] — not of [deleteFolder], which takes the folder out of
  /// the account for every device at once.
  ///
  /// Until this existed the menu offered only [deleteFolder], so someone
  /// who merely wanted this computer to stop syncing a folder removed it
  /// from their phone too, with nothing saying so.
  Future<void> stopSyncingHere(LvSyncFolder folder) async {
    if (_engine == null) return;
    await _onDemand?.forget(folder.stFolderId);
    await _engine!.removeFolder(folder.stFolderId);
  }

  /// Stops syncing [folder]: unregisters it from the local engine (if it's
  /// running) and from the server — so it leaves the account and every
  /// other device with it. For "only this computer", see [stopSyncingHere].
  /// [deleteFiles] only affects the SERVER's copy (see
  /// server/sync/service.go) — the local files this device synced are
  /// never touched by this call.
  Future<void> deleteFolder(
    LvSyncFolder folder, {
    bool deleteFiles = false,
  }) async {
    if (_engine != null) {
      await _onDemand?.forget(folder.stFolderId);
      await _engine!.removeFolder(folder.stFolderId);
    }
    // Someone else's folder: only this computer stops syncing it; the
    // folder and its sync on the server are its owner's.
    if (folder.isShared) return;
    await syncApi.deleteFolder(folder.id, deleteFiles: deleteFiles);
  }

  /// A shared, reconnecting stream of the server's Syncthing events for this
  /// user's folders — live status for [SyncFoldersScreen], not something the
  /// coordinator itself acts on.
  Stream<LvSyncEvent> watchEvents() => syncApi.watchEvents();

  /// Files this computer itself received or deleted, and files it failed
  /// on (its own engine's ItemFinished/FolderErrors) — the half of the activity the server's feed above never
  /// sees, since there the server is the sender. Call after [ensureReady].
  Stream<LvSyncEvent> watchLocalEvents() => engine
      .events(types: const ['ItemFinished', 'FolderErrors'])
      .map(LvSyncEvent.fromJson);

  /// Fires when this computer's engine notices a file or folder deleted
  /// here — what [TrashQuotaNotices] reacts to. Call after [ensureReady].
  Stream<void> watchLocalDeletions() => engine
      .events(types: const ['LocalChangeDetected'])
      .where((e) => (e['data'] as Map?)?['action'] == 'deleted');

  Future<void> dispose() async {
    _disposed = true;
    _watchdog?.cancel();
    await _onDemand?.stop();
    _onDemand = null;
    syncApi.closeEventsWatch();
    _routeTimer?.cancel();
    _routeTimer = null;
    _route = null;
    await _tunnel?.stop();
    _tunnel = null;
    await _starting?.stop();
    _starting = null;
    _engine = null;
  }
}
