import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import 'pass_lock.dart';
import 'polling_sync_engine.dart';
import 'storage_access.dart';
import 'sync_activity.dart';
import 'sync_marker.dart';
import 'sync_state_store.dart';

/// Syncthing event types that mean the SERVER's copy of a folder changed:
/// a scan picked up something written through the web API (see
/// server/http/sync_notice.go) or a pull from another device landed.
/// Everything else on that feed (state changes, progress, folder
/// summaries) would only start passes that find nothing to do.
const _serverChangeEvents = {'LocalIndexUpdated', 'LocalChangeDetected'};

/// How long to collect events before running a pass. The server scans and
/// indexes file by file, so a folder dropped on the web arrives here as a
/// burst — without this each file in it would start its own pass.
const _liveSyncDebounce = Duration(seconds: 3);

/// A folder has an "Itens ignorados" line this app cannot read, so it does
/// not sync rather than send what that line may be keeping out.
class IgnoreRulesUnsupported implements Exception {
  const IgnoreRulesUnsupported(this.line);

  final String line;

  @override
  String toString() => appStrings.ignoreUnsupported(line);
}

/// Bridges the remote sync API (SyncFolder CRUD, shared with the desktop
/// app) and this device's own local files via [PollingSyncEngine] — the
/// mobile counterpart to the desktop app's SyncCoordinator, which instead
/// bridges to a real local Syncthing engine. A mobile SyncFolder never has
/// a paired device or a Syncthing folder registration on this end: it's
/// created the same way (POST /api/sync/folders) but this app only ever
/// talks to it through plain file APIs.
class SyncCoordinator {
  SyncCoordinator({
    required this.syncApi,
    required LvApiClient client,
    required this.stateFilePath,
    this.lockHeld = false,
    this.shouldYield,
  }) : _engine = PollingSyncEngine(
         FilesApi(client),
         hasFullAccess: StorageAccess.hasAllFilesAccess,
         serverUrl: client.baseUrl,
         installId: () => _installId(stateFilePath),
       );

  /// Whoever made this one already holds the [PassLock] (the background
  /// pass, for all its folders).
  final bool lockHeld;

  /// The background pass: true once the open app asked for the turn.
  final bool Function()? shouldYield;

  final activity = SyncActivity();

  static Future<String> _installId(String stateFilePath) async {
    final file = File('${File(stateFilePath).parent.path}/install_id');
    if (file.existsSync()) {
      final id = file.readAsStringSync().trim();
      if (RegExp(r'^[0-9a-f]{16}$').hasMatch(id)) return id;
    }
    final random = Random.secure();
    final id = [
      for (var i = 0; i < 16; i++) random.nextInt(16).toRadixString(16),
    ].join();
    await file.writeAsString(id, flush: true);
    return id;
  }

  final SyncApi syncApi;
  final String stateFilePath;

  final PollingSyncEngine _engine;

  SyncStateStore get _store => SyncStateStore(stateFilePath);

  /// Creates the folder on the server and immediately links it to
  /// [localPath] on this device — without this, the folder would exist
  /// server-side with nothing on this end ever populating it.
  Future<LvSyncFolder> createFolder({
    required String label,
    required String serverPath,
    required LvSyncMode mode,
    required String localPath,
    List<String> ignorePatterns = const [],
  }) async {
    final folder = await syncApi.createFolder(
      path: serverPath,
      mode: mode,
      label: label,
    );
    // Before the link: the first pass must already know the rules.
    if (ignorePatterns.isNotEmpty) {
      try {
        await syncApi.setIgnorePatterns(folder.id, ignorePatterns);
      } catch (_) {
        // Not left half made: trying again would find the path taken.
        await syncApi.deleteFolder(folder.id);
        rethrow;
      }
    }
    await linkLocalFolder(folder.id, localPath);
    return folder;
  }

  Future<void> linkLocalFolder(String folderId, String localPath) async {
    final states = await _store.load();
    states[folderId] = SyncFolderState(localPath: localPath);
    await _store.save(states);
  }

  /// What [localPath]'s marker says, for deciding whether linking it is a
  /// resume, a mistake, or an ordinary new link. Null when it has none.
  SyncMarker? inspectLocalFolder(String localPath) => readSyncMarker(localPath);

  /// Links [folder] to [localPath] picking up where this phone left off,
  /// for a folder whose marker says it used to sync here (after the app
  /// was reinstalled, say).
  ///
  /// Unlike [linkLocalFolder] this does NOT start from an empty baseline:
  /// see [PollingSyncEngine.resumeBaseline] for why that matters and
  /// exactly what gets carried over. Returns what it managed to resume so
  /// the screen can say so.
  ///
  /// Scans BEFORE it writes: if the server listing fails, nothing is saved
  /// and the error reaches the caller, so the person retries the whole
  /// action. Writing first would leave a link with an empty baseline, and
  /// the next "Sincronizar agora" would quietly do the full cold start
  /// this exists to avoid.
  Future<ResumeBaseline> resumeLocalFolder(
    LvSyncFolder folder,
    String localPath,
    DateTime lastSyncAt,
  ) async {
    final baseline = await _engine.resumeBaseline(
      serverPath: folder.path,
      localPath: localPath,
      lastSyncAt: lastSyncAt,
    );
    final states = await _store.load();
    states[folder.id] = SyncFolderState(
      localPath: localPath,
      lastLocal: baseline.local,
      lastRemote: baseline.remote,
    );
    await _store.save(states);
    return baseline;
  }

  /// Stops syncing [folderId] on THIS phone and nothing more: the folder
  /// stays in the account, on the server and on the other devices, and the
  /// files already here are left where they are. It is the counterpart of
  /// [linkLocalFolder] — not of [deleteFolder], which removes the folder
  /// from the account.
  Future<void> unlinkLocalFolder(String folderId) async {
    final states = await _store.load();
    states.remove(folderId);
    await _store.save(states);
  }

  Future<String?> localPathFor(String folderId) async {
    final states = await _store.load();
    return states[folderId]?.localPath;
  }

  /// Every locally-linked folder's persisted state, keyed by folder ID —
  /// what SyncFoldersScreen reads to show each folder's real last-sync
  /// outcome (see SyncFolderState.lastSyncAt/lastSyncFailed) alongside the
  /// server's own folder list.
  Future<Map<String, SyncFolderState>> loadStates() => _store.load();

  Future<LvSyncFolder> setFolderPaused(String folderId, bool paused) =>
      syncApi.setFolderPaused(folderId, paused);

  /// Stops syncing [folder]: forgets the local-device mapping (if any) and
  /// removes it from the server. [deleteFiles] only affects the SERVER's
  /// copy (see server/sync/service.go) — files on this device are
  /// never touched by this call.
  Future<void> deleteFolder(
    LvSyncFolder folder, {
    bool deleteFiles = false,
  }) async {
    // Server call first: if it fails (network drop, mid-flight), the local
    // link to folder.localPath is still there afterward, so a retry has
    // something to retry against. Doing this the other way around used to
    // forget the local link even when the server call then failed — the
    // folder stayed live on the server, but relinking it locally later
    // looked like a brand new folder to this device, forcing a full
    // re-upload/re-download of everything instead of resuming.
    // Someone else's folder: only this phone stops syncing it.
    if (!folder.isShared) {
      await syncApi.deleteFolder(folder.id, deleteFiles: deleteFiles);
    }
    final states = await _store.load();
    states.remove(folder.id);
    await _store.save(states);
  }

  /// The last pass queued in this isolate; see [syncFolder].
  Future<void> _lastPass = Future.value();

  /// Runs one sync pass for [folder] if it has a local folder linked;
  /// returns null if it doesn't (nothing to sync yet on this device).
  ///
  /// One pass at a time: two over the same folder (a change made here and
  /// the server event it causes) both read the old baseline and sent the
  /// same file twice, the second archiving a version of the first.
  ///
  /// Asked again while the folder still waits its turn, it is the same pass.
  Future<SyncSummary?> syncFolder(LvSyncFolder folder) =>
      _queued[folder.id] ??= _enqueue(folder);

  final _queued = <String, Future<SyncSummary?>>{};

  Future<SyncSummary?> _enqueue(LvSyncFolder folder) {
    if (!activity.local.containsKey(folder.id)) {
      activity.set(folder.id, const FolderActivity(queued: true));
    }
    final pass = _lastPass.then((_) async {
      final lock = lockHeld ? null : await PassLock.acquire();
      _queued.remove(folder.id);
      activity.set(folder.id, const FolderActivity());
      try {
        return await _runPass(folder);
      } finally {
        lock?.release();
        activity.set(
          folder.id,
          _queued.containsKey(folder.id)
              ? const FolderActivity(queued: true)
              : null,
        );
      }
    });
    _lastPass = pass.then((_) {}, onError: (_) {});
    return pass;
  }

  Future<SyncSummary?> _runPass(LvSyncFolder folder) async {
    final state = (await _store.load())[folder.id];
    if (state == null) return null;

    try {
      // A folder shared with me has its path in my files (the server
      // resolves it); "Pode ver" only ever downloads.
      // Read before every pass, and no rules means no pass: going ahead
      // without them would send what the person asked to keep out.
      final lines = await syncApi
          .listIgnorePatterns(folder.id)
          .timeout(PollingSyncEngine.listingLimit);
      final IgnoreRules rules;
      try {
        rules = IgnoreRules.parse(lines);
      } on FormatException catch (e) {
        throw IgnoreRulesUnsupported('${e.source}');
      }
      final summary = await _engine.syncOnce(
        serverPath: folder.path,
        mode: folder.canEdit ? folder.mode : LvSyncMode.sendOnly,
        state: state,
        folderId: folder.id,
        ignore: rules,
        onProgress: TransferMeter((a) => activity.set(folder.id, a)).call,
        checkpoint: () => _save(folder.id, state, state),
        yieldNow: shouldYield,
        onFileDone: activity.fileDone,
      );
      if (summary.offline) {
        await _save(
          folder.id,
          state,
          summary.yielded ? state : state.waiting(),
        );
        return summary;
      }
      // A pass that ran but had per-item failures (PollingSyncEngine keeps
      // going on those, see its own per-item try/catch) still counts as a
      // failed attempt for the badge — "some files didn't sync" is exactly
      // what that badge exists to surface.
      // So does one that refused to run (summary.warning).
      await _savePass(
        folder.id,
        state,
        failed: summary.failed > 0 || summary.warning != null,
      );
      return summary;
    } catch (e) {
      if (isConnectionError(e)) {
        await _save(folder.id, state, state.waiting());
      } else {
        await _savePass(folder.id, state, failed: true);
      }
      rethrow;
    }
  }

  /// Reads the file again instead of writing back what the pass started
  /// from: a folder linked or unlinked meanwhile would be undone.
  Future<void> _savePass(
    String folderId,
    SyncFolderState state, {
    required bool failed,
  }) => _save(folderId, state, state.withLastSync(failed: failed));

  Future<void> _save(
    String folderId,
    SyncFolderState startedFrom,
    SyncFolderState now,
  ) async {
    final states = await _store.load();
    if (states[folderId]?.localPath != startedFrom.localPath) return;
    states[folderId] = now;
    await _store.save(states);
  }

  /// Syncs every non-paused, locally-linked folder — what a periodic
  /// background pass (or a manual "sincronizar agora" on the folder list)
  /// runs. Folders with no local link, or paused server-side, are skipped
  /// silently rather than being an error.
  ///
  /// Without a connection it stops at the first folder that finds out: the
  /// others were not even tried, so nothing is recorded about them.
  Future<Map<String, SyncSummary>> syncAll(List<LvSyncFolder> folders) async {
    final results = <String, SyncSummary>{};
    final states = await _store.load();
    final todo = [
      for (final f in folders)
        if (!f.paused && states.containsKey(f.id)) f,
    ];
    // The whole line shows at once; each one's turn comes below.
    for (final folder in todo) {
      if (!activity.local.containsKey(folder.id)) {
        activity.set(folder.id, const FolderActivity(queued: true));
      }
    }
    for (final folder in todo) {
      try {
        final summary = await syncFolder(folder);
        if (summary != null) results[folder.id] = summary;
        if (summary?.offline ?? false) break;
      } catch (e) {
        if (isConnectionError(e)) {
          results[folder.id] = const SyncSummary(offline: true);
          break;
        }
        results[folder.id] = SyncSummary(
          failed: 1,
          failureReason: e is StorageAccessDenied || e is IgnoreRulesUnsupported
              ? '$e'
              : friendlyErrorMessage(e),
        );
        // One folder throwing (network blip mid-transfer, a permission
        // revoked for photos, etc.) used to abort every folder after it in
        // this same pass — syncFolder already recorded the failure for
        // this folder's own badge; the rest still deserve their own
        // attempt this pass instead of silently being skipped.
      }
    }
    for (final folder in todo) {
      if (activity.local[folder.id]?.queued == true &&
          !_queued.containsKey(folder.id)) {
        activity.set(folder.id, null);
      }
    }
    return results;
  }

  bool _takingOver = false;

  /// The background pass works ~10 minutes at a time, then waits for
  /// Android to call it again — a big upload stood still for minutes with
  /// the app open (2026-12-01). Called with the app in front: the
  /// background pass stops at its next piece and this one continues the
  /// same upload (same key), under the foreground notification.
  /// [evenIfIdle]: also with nothing moving in the background — opening the
  /// app runs a pass, so an upload stopped by closing it continues at once.
  Future<void> takeOverFromBackground({bool evenIfIdle = false}) async {
    if (lockHeld || _takingOver || (!evenIfIdle && activity.remote.isEmpty)) {
      return;
    }
    _takingOver = true;
    try {
      PassLock.askToYield();
      await syncAll(await syncApi.listFolders(includeShared: true));
    } catch (_) {
      // Each folder's badge already says what went wrong.
    } finally {
      _takingOver = false;
    }
  }

  StreamSubscription<LvSyncEvent>? _liveSub;
  Timer? _liveTimer;
  bool _livePassRunning = false;
  final _changedStFolderIds = <String>{};

  /// Keeps this phone within seconds of the server WHILE THE APP IS OPEN,
  /// by reacting to the server's own event feed instead of waiting for the
  /// next periodic pass (background latency is unchanged: 15 min is the
  /// least Android grants periodic work). This is the one gap between this
  /// engine and the desktop's real Syncthing that closes with no Syncthing
  /// at all — see docs/decisoes/motor-do-android.md.
  ///
  /// Idempotent, and quiet by design: a folder not linked on this phone is
  /// skipped by [syncFolder], and a failed pass is already recorded on the
  /// folder's own badge.
  void startLiveSync() {
    activity.listenToBackground();
    _liveSub ??= syncApi.watchEvents().listen((event) {
      if (!_serverChangeEvents.contains(event.type)) return;
      // The feed names folders by their Syncthing ID, not ours.
      final stFolderId = event.folderId;
      if (stFolderId == null) return;
      _changedStFolderIds.add(stFolderId);
      _liveTimer?.cancel();
      _liveTimer = Timer(_liveSyncDebounce, _syncChangedFolders);
    });
  }

  Future<void> stopLiveSync() async {
    activity.stopListening();
    _liveTimer?.cancel();
    _liveTimer = null;
    _changedStFolderIds.clear();
    final sub = _liveSub;
    _liveSub = null;
    await sub?.cancel();
  }

  Future<void> _syncChangedFolders() async {
    // A pass of our own makes the server scan what we just uploaded, which
    // comes back as more events: waiting for the running pass instead of
    // starting a second one keeps those from stacking up. The pending set
    // is deliberately NOT cleared here — a real change that arrived
    // mid-pass still has to be picked up.
    if (_livePassRunning) {
      _liveTimer = Timer(_liveSyncDebounce, _syncChangedFolders);
      return;
    }
    final changed = Set<String>.from(_changedStFolderIds);
    _changedStFolderIds.clear();
    if (changed.isEmpty) return;

    _livePassRunning = true;
    try {
      final folders = await syncApi.listFolders(includeShared: true);
      await syncAll(
        folders.where((f) => changed.contains(f.stFolderId)).toList(),
      );
    } catch (_) {
      // Live sync is a latency nicety, never the guarantee: the periodic
      // pass retries, and syncFolder already flagged whatever failed.
    } finally {
      _livePassRunning = false;
    }
  }
}
