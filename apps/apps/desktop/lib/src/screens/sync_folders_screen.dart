import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_ui/lv_ui.dart';

import '../activity/activity_log.dart';
import '../desktop/background_controller.dart';
import '../desktop/open_path.dart';
import '../l10n/l10n.dart';
import '../notifications/trash_quota_notice.dart';
import '../session/session_provider.dart';
import '../sync/ignore_patterns.dart';
import '../sync/local_only.dart';
import '../sync/sync_coordinator.dart' show LocalFolderInUse;
import '../sync/folders_here.dart';
import '../sync/on_demand.dart';
import '../sync/on_demand_service.dart';
import '../sync/sync_event_description.dart';
import '../sync/transfer_progress.dart';
import '../theme/app_theme.dart';
import '../widgets/app_shell.dart';
import '../widgets/content_panel.dart';
import '../widgets/dialog_title.dart';
import '../widgets/sync_status_icon.dart';
import 'adopt_folder_dialog.dart';
import 'new_folder_dialog.dart';

class SyncFoldersScreen extends ConsumerStatefulWidget {
  const SyncFoldersScreen({super.key, this.openNewFolder = false});

  /// Open "Sincronizar pasta" right away (the action was used from
  /// another tab).
  final bool openNewFolder;

  @override
  ConsumerState<SyncFoldersScreen> createState() => _SyncFoldersScreenState();
}

class _SyncFoldersScreenState extends ConsumerState<SyncFoldersScreen> {
  Future<List<LvSyncFolder>>? _future;

  /// "A Lixeira ocupa… da sua cota" — shown while it keeps a nearly full
  /// quota, for whoever missed the notification (trashQuotaBannerText).
  String? _trashBanner;
  Timer? _trashBannerDebounce;

  /// Bumped when a folder settles on the server, so its card re-reads an
  /// open tree — a deleted file used to stay listed until the tab changed.
  final Map<String, int> _treeVersion = {};
  Object? _prepareError;

  /// Live per-folder state, keyed by stFolderId — the raw (English) state
  /// name from a StateChanged event's "to" field, filled in as events
  /// arrive; not part of the folder list response itself.
  /// SyncStatusVisual.forFolder is what turns it into an icon/color/label.
  final Map<String, String> _liveState = {};

  /// Item path currently being transferred for a folder, keyed by
  /// stFolderId — filled in on ItemStarted, cleared on the matching
  /// ItemFinished. Syncthing's own events give this for free, no polling
  /// needed just to know WHICH file is in flight.
  final Map<String, String> _currentItem = {};

  /// Per-folder facts only the one-shot seed knows (keyed by stFolderId):
  /// the disk monitor's "marker gone", the open conflict count, and folders
  /// whose status request failed — so they read "Estado indisponível"
  /// instead of spinning forever.
  final Set<String> _diskMissing = {};
  final Map<String, int> _conflicts = {};

  /// Files THIS computer failed to sync, per stFolderId (local engine).
  /// The server's status only knows its own side: without this, a file
  /// this PC cannot write sat under a green "Em dia".
  final Map<String, int> _localErrors = {};

  /// Folders stopped in error on THIS computer (local engine state), with
  /// the engine's reason — the card says why, not just "Erro".
  final Map<String, String> _localFolderError = {};

  /// The folder state to show: an error on this computer wins over
  /// whatever the server reports.
  String? _stateFor(String stFolderId) {
    if (_localFolderError.containsKey(stFolderId)) return 'error';
    final server = _liveState[stFolderId];
    // The state shown is the server's: a folder just added is empty and
    // "idle" there while this computer is still reading its files — it
    // read "Em dia" for the 10-15 s before anything moved.
    if (server == 'idle' && _localBusy[stFolderId] != null) {
      return _localBusy[stFolderId];
    }
    return server;
  }

  static const _busyStates = {
    'scanning',
    'scan-waiting',
    'syncing',
    'sync-preparing',
    'sync-waiting',
  };

  /// This computer's engine state per folder while it is busy (scanning,
  /// sending): the server's events say nothing about this side.
  final Map<String, String> _localBusy = {};
  final Set<String> _watchingLocal = {};

  /// Polls this computer's state of [id] every 2 s until it settles.
  Future<void> _watchLocalBusy(String id) async {
    if (!_watchingLocal.add(id)) return;
    try {
      while (mounted && _localBusy.containsKey(id)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        final engine = ref.read(sessionProvider).syncCoordinator?.engine;
        if (engine == null || !mounted) break;
        final st = await engine.localFolderStatus(id);
        if (!mounted) break;
        setState(() {
          if (_busyStates.contains(st.state)) {
            _localBusy[id] = st.state;
          } else {
            _localBusy.remove(id);
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _localBusy.remove(id));
    } finally {
      _watchingLocal.remove(id);
    }
  }

  int _fileErrors(String stFolderId) =>
      (_status[stFolderId]?.fileErrors ?? 0) + (_localErrors[stFolderId] ?? 0);

  /// Where each folder lives on this computer, keyed by stFolderId — read
  /// from the local engine once it is running.
  Map<String, String> _localPaths = const {};

  /// Null until the person clicks the section header: before that the
  /// default below decides.
  bool? _otherDevicesOpen;

  /// How many "Itens ignorados" rules each folder has (by folder id) — a
  /// folder with exclusions used to look exactly like one without.
  Map<String, int> _ignoreRules = const {};

  /// This computer's own rules per folder (by Syncthing folder id): the
  /// subfolders it leaves on the server ("Não baixar neste computador").
  Map<String, List<String>> _localOnly = const {};
  final Set<String> _unavailable = {};

  /// False once a check found this computer's Syncthing not connected to
  /// the server's; null until the first check, a minute in, so the normal
  /// few seconds of connecting at start never show as "no connection".
  bool? _serverConnected;

  /// Last full status per folder (keyed by stFolderId) — feeds the card's
  /// "verificada há… · última alteração há…" line.
  final Map<String, LvFolderStatus> _status = {};

  /// The owner's paired devices, for the summary's 24 h rule; null while
  /// unknown (not loaded yet, or the request failed).
  List<LvDeviceLink>? _devices;

  /// Byte-level completion percentage (0-100) for a folder actively
  /// transferring, keyed by stFolderId — Syncthing doesn't push this via
  /// events, so it's polled directly from THIS device's own local engine
  /// (GET /rest/db/completion, see SyncthingLocalEngine.folderCompletion)
  /// only while that folder has an entry in [_currentItem]. No new backend
  /// endpoint needed: this is a local loopback call the desktop app's own
  /// bundled Syncthing already answers.
  final Map<String, double> _completion = {};

  /// What each transferring folder still lacks, turned into "X de Y · MB/s
  /// · tempo · faltam N arquivos" (TransferProgress) — the percentage above
  /// is about the whole folder, not about what is arriving.
  Map<String, TransferProgress> get _progress =>
      ref.read(sessionProvider).syncCoordinator?.transferProgress ??
      _noSessionProgress;
  final Map<String, TransferProgress> _noSessionProgress = {};
  StreamSubscription<LvSyncEvent>? _eventsSub;
  Timer? _completionPoll;

  /// Re-reads statuses and device presence every minute, so the summary and
  /// the "verificada há…" lines don't freeze at whatever was true when the
  /// list was opened (a device that connects later, times that move on).
  Timer? _statusPoll;

  /// The folders last listed — what the event handler and [_statusPoll]
  /// refresh. Includes folders others shared with me that sync on the
  /// server (`isShared`).
  List<LvSyncFolder> _folders = const [];

  @override
  void initState() {
    super.initState();
    _prepareAndLoad();
    if (widget.openNewFolder) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await _openNewFolderDialog();
        // Then drop ?nova=1 so coming back to this tab doesn't reopen it —
        // only after the dialog, which must finish on this same state.
        if (mounted) context.go('/sincronizacao');
      });
    }
    _completionPoll = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _pollCompletion(),
    );
    _statusPoll = Timer.periodic(const Duration(minutes: 1), (_) {
      _refreshDevices();
      _refreshList();
      _seedLiveState(_folders);
      _checkServerConnection();
    });
  }

  OnDemandService? _onDemand;

  void _onDemandChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _onDemand?.revision.removeListener(_onDemandChanged);
    _eventsSub?.cancel();
    _trashBannerDebounce?.cancel();
    _completionPoll?.cancel();
    _statusPoll?.cancel();
    super.dispose();
  }

  Future<void> _checkServerConnection() async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    final serverDeviceId = coordinator?.serverDeviceId;
    if (coordinator == null || serverDeviceId == null) return;
    try {
      final connected = await coordinator.engine.isConnected(serverDeviceId);
      if (mounted && connected != _serverConnected) {
        setState(() => _serverConnected = connected);
      }
    } catch (_) {
      // Engine busy or restarting: keep the last answer.
    }
  }

  Future<void> _pollCompletion() async {
    if (_currentItem.isEmpty) return;
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    final serverDeviceId = coordinator.serverDeviceId;
    for (final folderId in _currentItem.keys.toList()) {
      try {
        final local = await coordinator.engine.folderCompletion(folderId);
        final peer = serverDeviceId == null
            ? null
            : await coordinator.engine.folderCompletion(
                folderId,
                device: serverDeviceId,
              );
        final pct = effectiveCompletion(
          local: local.completion,
          peer: peer?.completion,
        );
        // Downloading, this computer lacks bytes; uploading, the server
        // does — whichever side is further behind is what is moving.
        final needBytes = peer != null && peer.needBytes > local.needBytes
            ? peer.needBytes
            : local.needBytes;
        final needItems = peer != null && peer.needItems > local.needItems
            ? peer.needItems
            : local.needItems;
        final uploading = peer != null && peer.needBytes > local.needBytes;
        if (!mounted) return;
        setState(() {
          _completion[folderId] = pct;
          (_progress[folderId] ??= TransferProgress()).add(
            needBytes: needBytes,
            needItems: needItems,
            uploading: uploading,
          );
        });
      } catch (_) {
        // Best-effort — a transient failure just skips this folder for
        // this tick, the next one tries again.
      }
    }
    // Stop tracking folders that finished between polls — otherwise a
    // stale percentage would flash briefly the next time that same folder
    // starts a new transfer.
    _completion.removeWhere((id, _) => !_currentItem.containsKey(id));
    // Not _progress: back on this tab, a folder still transferring has no
    // current item until its next ItemStarted, and dropping its entry here
    // put the bar back at 0. ItemFinished still removes it.
  }

  Future<void> _prepareAndLoad() async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    // The list only needs the server's API — show it right away instead of
    // after ensureReady, which starts the local Syncthing on first use and
    // made the screen sit on a spinner for seconds.
    _reload();
    try {
      await coordinator.ensureReady();
      if (!mounted) return;
      _eventsSub ??= coordinator.watchEvents().listen(_onEvent);
      if (_onDemand == null && coordinator.onDemand != null) {
        _onDemand = coordinator.onDemand!
          ..revision.addListener(_onDemandChanged);
      }
      _loadLocalPaths();
      // The local engine takes a few seconds to connect after starting; the
      // first device read can still say "not connected". Read again then,
      // not only at the next minute tick.
      Future.delayed(const Duration(seconds: 10), () {
        if (mounted) _refreshDevices();
      });
    } catch (e) {
      setState(() => _prepareError = e);
    }
  }

  /// The folder being brought onto this computer, if any.
  String? _adopting;

  /// The ones that fail this are not missing: they are the section at the
  /// end of the list, where they can be taken onto this computer.
  bool _here(LvSyncFolder folder) => folderIsHere(folder, _localPaths);

  Future<void> _loadLocalPaths() async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    try {
      final paths = await coordinator.engine.folderPaths();
      if (mounted) {
        setState(() => _localPaths = paths);
      }
      await _loadLocalOnly();
    } catch (_) {
      // Engine not running (yet): the card just shows the server side.
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _loadLocalOnly() async {
    final engine = ref.read(sessionProvider).syncCoordinator?.engine;
    if (engine == null) return;
    final rules = <String, List<String>>{};
    for (final f in _folders) {
      try {
        rules[f.stFolderId] = await engine.localIgnores(f.stFolderId);
      } catch (_) {
        // Not on this computer (yet): nothing excluded here.
      }
    }
    if (mounted) setState(() => _localOnly = rules);
  }

  /// "Não baixar neste computador" / "Baixar neste computador" on a
  /// subfolder: this computer's own rules only — the server and the other
  /// devices keep it. Excluding then offers to free the space, but only
  /// deletes the local copy when every file in it is on the server with
  /// the same size (planFreeSpace); deleting an excluded path is never
  /// sent to the server (Syncthing marks it ignored, not deleted).
  Future<void> _toggleLocalOnly(
    LvSyncFolder folder,
    LvSyncTreeNode node,
    VoidCallback refreshTree,
  ) async {
    final engine = ref.read(sessionProvider).syncCoordinator?.engine;
    if (engine == null) return;
    final l10n = context.l10n;
    final id = folder.stFolderId;
    final name = node.name;
    try {
      final rules = await engine.localIgnores(id);
      final exclude = !isLocalOnlyExcluded(node.path, rules);
      await engine.setLocalIgnores(
        id,
        setLocalOnlyExcluded(rules, node.path, excluded: exclude),
      );
      await _loadLocalOnly();
      refreshTree();
      if (!mounted) return;
      if (!exclude) {
        _snack(l10n.syncFoldersDownloadedAgain(name));
        return;
      }
      // Let the engine take the rule in (a scan) before touching files.
      await engine.rescanFolder(id);
      for (var i = 0; i < 20; i++) {
        final st = await engine.localFolderStatus(id);
        if (st.state == 'idle') break;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      final root = _localPaths[id];
      if (root == null || !mounted) return;
      final local = Directory('$root${node.path}');
      final plan = planFreeSpace(local, node);
      if (plan.nothingHere) {
        _snack(l10n.syncFoldersServerOnlyNothingHere(name));
        return;
      }
      // Only what the engine already ignores can be deleted here without
      // being deleted on the server.
      var notIgnored = 0;
      if (plan.safe) {
        for (final f in plan.files.keys) {
          final path = '${node.path.substring(1)}/$f';
          if (!await engine.isIgnoredHere(id, path)) notIgnored++;
        }
      }
      if (!mounted) return;
      if (notIgnored > 0) {
        _snack(l10n.syncFoldersNotDownloadedTitle(name));
        return;
      }
      await _offerFreeSpace(name, local, plan);
    } catch (e) {
      if (!mounted) return;
      _snack(l10n.syncFoldersChangeFailed(name, friendlyErrorMessage(e)));
    }
  }

  Future<void> _offerFreeSpace(
    String name,
    Directory local,
    FreeSpacePlan plan,
  ) async {
    final l10n = context.l10n;
    if (!plan.safe) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: DialogIconTitle(
            icon: Icons.cloud_off_outlined,
            text: l10n.syncFoldersNotDownloadedTitle(name),
            color: Theme.of(context).colorScheme.primary,
          ),
          content: Text(
            l10n.syncFoldersCopyStaysNotOnServer(plan.notOnServer.length),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l10n.syncFoldersGotIt),
            ),
          ],
        ),
      );
      return;
    }
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.cloud_outlined,
          text: l10n.syncFoldersServerOnlyTitle(name),
          color: Theme.of(context).colorScheme.primary,
        ),
        content: Text(
          l10n.syncFoldersFreeSpaceOffer(formatFileSize(plan.localBytes)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.syncFoldersKeepCopy),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.syncFoldersDeleteLocalCopy),
          ),
        ],
      ),
    );
    if (delete != true) return;
    try {
      final stayed = deleteLocalCopy(local, plan);
      if (!mounted) return;
      if (stayed > 0) {
        _snack(l10n.syncFoldersCopyStaysNotOnServer(stayed));
      } else {
        _snack(l10n.syncFoldersFreed(formatFileSize(plan.localBytes), name));
      }
    } catch (e) {
      if (mounted) {
        _snack(l10n.syncFoldersDeleteLocalCopyFailed(name));
      }
    }
  }

  /// Arquivos virtuais on or off (locais) for a whole folder.
  Future<void> _toggleOnDemand(LvSyncFolder folder) async {
    final service = _onDemand;
    if (service == null) return;
    final on = service.isOnDemand(folder.stFolderId);
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: on ? Icons.download_done : Icons.cloud_outlined,
          text: on
              ? l10n.syncFoldersUseLocalTitle
              : l10n.syncFoldersUseVirtualTitle,
          color: Theme.of(context).colorScheme.primary,
        ),
        content: Text(
          on
              ? l10n.syncFoldersUseLocalBody(folder.label)
              : l10n.syncFoldersUseVirtualBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              on ? l10n.syncFoldersDownloadAll : l10n.syncFoldersUseVirtual,
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      if (on) {
        await service.disable(folder.stFolderId);
      } else {
        await service.enable(folder.stFolderId);
      }
      await _loadLocalOnly();
    } catch (e) {
      if (mounted) {
        _snack(
          l10n.syncFoldersChangeFailed(folder.label, friendlyErrorMessage(e)),
        );
      }
    }
  }

  Future<void> _onDemandAction(
    LvSyncFolder folder,
    _OnDemandAction action,
    String? path,
    VoidCallback refreshTree,
  ) async {
    final service = _onDemand;
    if (service == null) return;
    final id = folder.stFolderId;
    final name = path?.split('/').last ?? folder.label;
    final l10n = context.l10n;
    try {
      switch (action) {
        case _OnDemandAction.download:
          await service.download(id, path!);
          _snack(l10n.syncFoldersDownloading(name));
        case _OnDemandAction.pin:
          await service.setPinned(id, path!, true);
          _snack(l10n.syncFoldersPinned(name));
        case _OnDemandAction.unpin:
          await service.setPinned(id, path!, false);
          _snack(l10n.syncFoldersUnpinned(name));
        case _OnDemandAction.freeSpace:
          final freed = await service.freeSpace(id, path!);
          _snack(
            freed > 0
                ? l10n.syncFoldersFreed(formatFileSize(freed), name)
                : l10n.syncFoldersNothingHere(name),
          );
        case _OnDemandAction.confirmDeletes:
          await service.confirmDeletes(id);
          _snack(l10n.syncFoldersWentToServerTrash);
        case _OnDemandAction.restoreDeleted:
          await service.restoreDeleted(id);
          _snack(l10n.syncFoldersFilesBack);
      }
    } on NotOnServerYet catch (e) {
      if (!mounted) return;
      _snack(
        e.paths.length == 1
            ? l10n.syncFoldersOneStayed(e.paths.first.split('/').last)
            : l10n.syncFoldersManyStayed(e.paths.length),
      );
    } catch (e) {
      if (mounted) {
        _snack(l10n.syncFoldersChangeFailed(name, friendlyErrorMessage(e)));
      }
    }
    refreshTree();
  }

  Future<void> _loadIgnoreRules(List<LvSyncFolder> folders) async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final api = SyncApi(client);
    final counts = <String, int>{};
    for (final f in folders) {
      try {
        counts[f.id] = (await api.listIgnorePatterns(f.id))
            .map((l) => l.trim())
            .where((l) => l.isNotEmpty && !l.startsWith('//'))
            .length;
      } catch (_) {
        // Only a hint on the card.
      }
    }
    if (mounted) setState(() => _ignoreRules = counts);
  }

  /// Opens the folder in the desktop's file manager.
  Future<void> _openLocal(String? path) async {
    if (path == null) return;
    try {
      if (!await openPath(path)) throw StateError('open failed');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.syncFoldersOpenFailed(_tildePath(path))),
        ),
      );
    }
  }

  void _onEvent(LvSyncEvent event) {
    final folderId = event.folderId;
    if (folderId == null) return;

    if (event.type == 'StateChanged') {
      final to = event.data['to'] as String?;
      if (to == null) return;
      setState(() {
        _liveState[folderId] = to;
        _unavailable.remove(folderId);
        // What the folder holds may have changed (a delete applied, a file
        // received): re-read an open tree.
        if (to == 'idle') {
          _treeVersion[folderId] = (_treeVersion[folderId] ?? 0) + 1;
        }
      });
      // A folder that just settled has new "verificada/última alteração"
      // times and maybe new conflicts: read them now, not at the next poll.
      if (to == 'idle') {
        final settled = _folders.where((f) => f.stFolderId == folderId);
        if (settled.isNotEmpty) _seedLiveState(settled.toList());
        // A folder renamed on the web settles again at its new address.
        _refreshList();
        // And the Lixeira may hold more (or less) now: one re-read for a
        // burst of folders settling.
        _trashBannerDebounce?.cancel();
        _trashBannerDebounce = Timer(
          const Duration(seconds: 2),
          _refreshTrashBanner,
        );
      }
      return;
    }

    final newItem = currentItemAfterEvent(
      previousItem: _currentItem[folderId],
      event: event,
    );
    if (newItem == _currentItem[folderId]) return;
    setState(() {
      if (newItem == null) {
        _currentItem.remove(folderId);
        _completion.remove(folderId);
        _progress.remove(folderId);
      } else {
        _currentItem[folderId] = newItem;
      }
    });
  }

  /// [_reload] without the spinner, and keeping the list on a failure.
  Future<void> _refreshList() async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final shown = _future;
    try {
      final folders = await SyncApi(client).listFolders(includeShared: true);
      // A reload started meanwhile is newer than this answer.
      if (!mounted || _future != shown) return;
      setState(() {
        _folders = folders;
        _future = SynchronousFuture(folders);
      });
    } catch (_) {
      // Offline: the next tick tries again.
    }
  }

  void _reload() {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final future = SyncApi(client).listFolders(includeShared: true);
    setState(() {
      _prepareError = null;
      _future = future;
    });

    future.then((folders) {
      _folders = folders;
      _loadLocalPaths();
      _loadIgnoreRules(folders);
      return _seedLiveState(folders);
    });
    _refreshDevices();
    _refreshTrashBanner();
  }

  /// "Excluir" on an item of a folder's tree: deleted on the server, the
  /// same way as on the web — so it goes to the Lixeira (and works while
  /// the quota holds the folder, or for an item ignored here) — and
  /// Syncthing then removes it from this computer and the other devices.
  Future<bool> _deleteNode(LvSyncFolder folder, LvSyncTreeNode node) async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return false;
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        // Same words as the web: it goes to the Lixeira and comes back, so
        // no red — red is for "Excluir definitivamente" there.
        title: DialogIconTitle(
          icon: Icons.delete_outline,
          text: l10n.syncFoldersTrashTitle(node.name),
        ),
        content: Text(l10n.syncFoldersTrashBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.syncFoldersMoveToTrash),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return false;
    // Someone else's folder: through the share, from its root.
    final files = folder.grantId == null
        ? FilesApi(client)
        : FilesApi.shared(client, folder.grantId!);
    final serverPath =
        (folder.grantId == null
                ? '/${folder.path}/${node.path}'
                : '/${node.path}')
            .replaceAll(RegExp('/+'), '/');
    try {
      await files.delete(serverPath);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              node.isDir
                  ? l10n.syncFoldersDeleteFolderFailed(friendlyErrorMessage(e))
                  : l10n.syncFoldersDeleteFileFailed(friendlyErrorMessage(e)),
            ),
          ),
        );
      }
      return false;
    }
    if (!mounted) return true;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.syncFoldersWentToTrash(node.name)),
        persist: false,
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: l10n.syncFoldersOpenTrash,
          onPressed: () => context.go('/lixeira'),
        ),
      ),
    );
    _refreshTrashBanner();
    return true;
  }

  Future<void> _refreshTrashBanner() async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final api = SyncApi(client);
    try {
      final disk = await api.usage();
      // The retention call walks the old versions: only when it can matter.
      final nearlyFull =
          disk.quota && disk.total > 0 && disk.used / disk.total >= 0.9;
      final text = nearlyFull
          ? trashQuotaBannerText(disk, await api.retention())
          : null;
      if (mounted && text != _trashBanner) setState(() => _trashBanner = text);
    } catch (_) {
      // Only a hint.
    }
  }

  void _refreshDevices() {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    SyncApi(client).listDevices().then(
      (devices) {
        if (mounted) setState(() => _devices = devices);
      },
      onError: (Object _) {
        if (mounted) setState(() => _devices = null);
      },
    );
  }

  /// Fetches each just-listed folder's REAL current state once, for any
  /// folder this client hasn't seen a StateChanged event for yet.
  /// Syncthing only emits that event on a transition (see
  /// SyncStatusVisual's default case) — a folder already idle before this
  /// screen opened (or before the last reconnect) would otherwise show the
  /// generic "unknown" status forever, with nothing left to ever correct
  /// it, since nothing about it is actually changing.
  Future<void> _seedLiveState(List<LvSyncFolder> folders) async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final syncApi = SyncApi(client);
    // All folders at once: one after the other, a few folders were enough
    // to leave the last badges on "unknown" for a noticeable while.
    await Future.wait(folders.map((f) => _seedOne(syncApi, f)));
  }

  Future<void> _seedOne(SyncApi syncApi, LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    try {
      final local = await coordinator?.engine.localFolderStatus(
        folder.stFolderId,
      );
      // Stopped here, but the disk (its .stfolder marker) is back: resume
      // now instead of waiting out the engine's own retry backoff.
      final localPath = _localPaths[folder.stFolderId];
      if (local != null &&
          local.state == 'error' &&
          localPath != null &&
          Directory('$localPath/.stfolder').existsSync()) {
        await coordinator?.engine.rescanFolder(folder.stFolderId);
      }
      if (local != null && mounted) {
        setState(() {
          _localErrors[folder.stFolderId] = local.errors;
          if (_busyStates.contains(local.state)) {
            _localBusy[folder.stFolderId] = local.state;
          } else {
            _localBusy.remove(folder.stFolderId);
          }
          if (local.state == 'error') {
            _localFolderError[folder.stFolderId] = local.error;
          } else {
            _localFolderError.remove(folder.stFolderId);
          }
        });
        if (_localBusy.containsKey(folder.stFolderId)) {
          unawaited(_watchLocalBusy(folder.stFolderId));
        }
      }
    } catch (_) {
      // Local engine not running (yet): only the server side is known.
    }
    // Conflicts change without any StateChanged event, so they're
    // refreshed on every reload, not only for never-seen folders.
    try {
      final conflicts = await syncApi.listConflicts(folder.id);
      if (!mounted) return;
      setState(() => _conflicts[folder.stFolderId] = conflicts.length);
    } on LvApiException catch (e) {
      // Removed from the account elsewhere (the web, the phone, a revoked
      // share): the list is stale. Without this the screen kept asking for
      // it every minute for as long as it stayed open — seen as a 404 per
      // minute in the server log for almost a day.
      // Only when the folder is really gone from the account: a 404 for a
      // folder that still exists (a server without this route) would
      // otherwise reload in a loop.
      if (e.statusCode == 404 && mounted) {
        final current = await syncApi
            .listFolders(includeShared: true)
            .catchError((_) => <LvSyncFolder>[folder]);
        if (mounted && !current.any((f) => f.id == folder.id)) _reload();
      }
    } catch (_) {
      // Best-effort: no count just means no conflict badge.
    }
    // The full status is refreshed on every reload too (its times keep
    // moving); only the live state defers to a StateChanged event that
    // already arrived, which is newer than this one-shot read.
    try {
      final status = await syncApi.folderStatus(folder.id);
      if (!mounted) return;
      final known = _liveState.containsKey(folder.stFolderId);
      setState(() {
        _status[folder.stFolderId] = status;
        _unavailable.remove(folder.stFolderId);
        if (status.diskMissing) {
          _diskMissing.add(folder.stFolderId);
        } else {
          _diskMissing.remove(folder.stFolderId);
        }
        // A paused folder reports an empty state: leave it unknown so a
        // later StateChanged (or the paused badge) decides.
        if (!known && status.state.isNotEmpty) {
          _liveState[folder.stFolderId] = status.state;
        }
      });
    } catch (_) {
      // A transient failure shows "Estado indisponível" until the folder's
      // next real StateChanged event or reload.
      if (!mounted) return;
      if (!_liveState.containsKey(folder.stFolderId)) {
        setState(() => _unavailable.add(folder.stFolderId));
      }
    }
  }

  static bool _allFoldersPaused(List<LvSyncFolder>? folders) =>
      folders != null && folders.isNotEmpty && folders.every((f) => f.paused);

  Future<void> _togglePauseAll(bool pause) async {
    try {
      await setAllSyncPaused(ref, pause: pause);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
    if (mounted) _reload();
  }

  Future<void> _togglePaused(LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    try {
      await coordinator.setFolderPaused(folder.id, !folder.paused);
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  /// Takes a folder the account has elsewhere onto this computer. The
  /// server is the only peer either way (see adoptFolder) — this computer
  /// never talks to the phone that has it.
  Future<void> _syncHere(LvSyncFolder folder) async {
    final session = ref.read(sessionProvider);
    final coordinator = session.syncCoordinator;
    final client = session.client;
    if (coordinator == null || client == null || _adopting != null) return;
    final name = folder.label.isEmpty ? folder.path : folder.label;
    final chosen = await showDialog<AdoptFolderResult>(
      context: context,
      builder: (context) => AdoptFolderDialog(client: client, folder: folder),
    );
    if (chosen == null || !mounted) return;

    setState(() => _adopting = folder.stFolderId);
    try {
      await coordinator.adoptFolder(
        folder,
        localPath: chosen.localPath,
        onDemand: chosen.onDemand,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.otherDevicesDone(name))),
      );
      _loadLocalPaths();
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.otherDevicesFailed(
              name,
              e is LocalFolderInUse ? '$e' : friendlyErrorMessage(e),
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _adopting = null);
    }
  }

  /// "Parar de sincronizar neste computador": the local half only. The
  /// folder stays in the account, so it reappears in the "other devices"
  /// section and can be taken back at any time.
  Future<void> _confirmStopHere(LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    final l10n = context.l10n;
    final name = folder.label.isEmpty ? folder.path : folder.label;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.phonelink_off,
          text: l10n.syncFoldersStopHereTitle,
        ),
        content: Text(
          // Someone else's folder already had wording for exactly this —
          // it was the only case the old single action handled correctly.
          folder.isShared
              ? l10n.syncFoldersRemoveSharedBody(
                  folder.path,
                  folder.ownerName ?? '',
                )
              : (_onDemand?.isOnDemand(folder.stFolderId) ?? false)
              ? l10n.syncFoldersStopHereOnDemandBody(name)
              : l10n.syncFoldersStopHereBody(name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.syncFoldersStopHereConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await coordinator.stopSyncingHere(folder);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.syncFoldersStopHereDone(name))),
      );
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> _confirmDelete(LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    final l10n = context.l10n;
    final name = folder.label.isEmpty ? folder.path : folder.label;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.sync_disabled,
          text: l10n.syncFoldersRemoveTitle,
        ),
        content: Text(
          (_onDemand?.isOnDemand(folder.stFolderId) ?? false)
              ? l10n.syncFoldersRemoveOnDemandBody(name)
              : l10n.syncFoldersRemoveBody(name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          // Same alert tone as the menu item that led here.
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.syncFoldersRemoveSync),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await coordinator.deleteFolder(folder);
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  /// Adds or removes a single `.stignore` line for exactly [node]'s path —
  /// the right-click "Ignorar"/"Parar de ignorar" action on a tree node,
  /// reusing the same list/setIgnorePatterns calls
  /// _IgnorePatternsDialog's free-text editor already uses (this is just a
  /// more targeted way to write to the same pattern list, not a separate
  /// mechanism).
  /// [refreshTree] re-reads the card's tree — after an undo too, which
  /// happens after the card's own refetch.
  Future<void> _toggleIgnore(
    LvSyncFolder folder,
    LvSyncTreeNode node,
    VoidCallback refreshTree,
  ) async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final syncApi = SyncApi(client);
    final l10n = context.l10n;
    try {
      final patterns = await syncApi.listIgnorePatterns(folder.id);
      final updated = toggleIgnorePattern(
        current: patterns,
        path: node.path,
        currentlyIgnored: node.ignored,
      );
      await syncApi.setIgnorePatterns(folder.id, updated);
      _loadIgnoreRules(_folders);
      if (!mounted) return;
      // It used to change silently, one click and no way back but the
      // same menu again.
      final name = node.path.split('/').where((p) => p.isNotEmpty).last;
      // A newer change replaces the message instead of queueing behind it,
      // and it leaves on its own (an action alone would keep it on screen).
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            persist: false,
            duration: const Duration(seconds: 10),
            content: Text(
              node.ignored
                  ? l10n.syncFoldersSyncsAgain(name)
                  : l10n.syncFoldersNowIgnored(name),
            ),
            action: SnackBarAction(
              label: l10n.syncFoldersUndo,
              onPressed: () async {
                try {
                  await syncApi.setIgnorePatterns(folder.id, patterns);
                  refreshTree();
                } catch (e) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(friendlyErrorMessage(e))),
                  );
                }
              },
            ),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  Future<void> _openIgnorePatternsDialog(LvSyncFolder folder) async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) =>
          _IgnorePatternsDialog(client: client, folderId: folder.id),
    );
    _loadIgnoreRules(_folders);
  }

  Future<void> _openNewFolderDialog() async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;

    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final l10n = context.l10n;

    final result = await showDialog<NewFolderFormResult>(
      context: context,
      builder: (context) => NewFolderDialog(
        client: client,
        syncedServerPaths: {
          for (final f in _folders) f.path.replaceAll(RegExp(r'^/+|/+$'), ''),
        },
      ),
    );
    if (result == null || !mounted) return;

    try {
      final folder = await coordinator.createFolder(
        label: result.label,
        serverPath: result.serverPath,
        mode: result.mode,
        localPath: result.localPath,
        onDemand: result.onDemand,
      );
      // Best-effort: the folder itself is already created at this point —
      // a failure here shouldn't look like the whole operation failed, just
      // warn that the patterns specifically didn't save.
      if (result.ignorePatterns.isNotEmpty) {
        final client = ref.read(sessionProvider).client;
        if (client != null) {
          try {
            await SyncApi(client)
                .setIgnorePatterns(folder.id, result.ignorePatterns);
          } catch (e) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    l10n.syncFoldersIgnoreNotSaved(friendlyErrorMessage(e)),
                  ),
                ),
              );
            }
          }
        }
      }
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.syncFoldersCreateFailed(
              e is LocalFolderInUse ? '$e' : friendlyErrorMessage(e),
            ),
          ),
        ),
      );
    }
  }

  /// The name this computer registered with the server — how it is found
  /// in the device list for "Este computador" and the summary.
  String get _thisDeviceName =>
      ref.read(sessionProvider).syncCoordinator?.deviceName ?? '';

  @override
  Widget build(BuildContext context) {
    // A Lixeira notice just went out: show the banner with it.
    ref.listen(trashNoticeProvider, (previous, next) => _refreshTrashBanner());
    // A failure on THIS computer (its engine's FolderErrors / a failed
    // ItemFinished) shows up in the activity log first: re-read the
    // statuses then, so the card stops saying "Em dia".
    ref.listen(activityLogProvider, (previous, next) {
      if (next.addedSince(previous).any((e) => e.isError)) {
        _seedLiveState(_folders);
      }
    });
    final l10n = context.l10n;
    return AppShell(
      currentIndex: 0,
      onPrimaryAction: _openNewFolderDialog,
      onRefresh: _reload,
      primaryAction: AppShellAction(
        icon: Icons.add,
        // "Nova pasta" read as "create a folder" (and the server picker
        // has a real "Nova pasta aqui"); this adds a synced folder.
        label: l10n.syncFoldersAdd,
        tooltip: l10n.syncFoldersAddTooltip,
        onTap: _openNewFolderDialog,
      ),
      child: ContentPanel(
        child: _prepareError != null
            ? PanelMessage(
                icon: Icons.cloud_off_outlined,
                message: friendlyErrorMessage(
                  _prepareError!,
                  fallback: l10n.syncFoldersPrepareFailed,
                ),
                details: '$_prepareError',
                action: OutlinedButton.icon(
                  onPressed: _prepareAndLoad,
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.commonTryAgain),
                ),
              )
            : Column(
                children: [
                  FutureBuilder<List<LvSyncFolder>>(
                    future: _future,
                    builder: (context, snapshot) {
                      // Only what this computer syncs: pausing is
                      // server-side, so offering it with nothing here would
                      // stop folders that only live on another device.
                      final mine = snapshot.data?.where(_here).toList();
                      return _SyncFoldersHeader(
                        onRefresh: _reload,
                        allPaused: _allFoldersPaused(mine),
                        // Hidden when nothing is the owner's to pause or
                        // resume: folders the server paused (disk, quota)
                        // come back on their own.
                        onTogglePauseAll:
                            (mine?.where((f) => !_autoPaused(f)).isEmpty ??
                                true)
                            ? null
                            : () => _togglePauseAll(!_allFoldersPaused(mine)),
                        // Where the files are — this computer by name, the
                        // others with their presence — instead of a raw
                        // hostname "visto há…" under "Tudo em dia".
                        places: mine == null
                            ? ''
                            : placesLine(
                                _devices,
                                thisDeviceName: _thisDeviceName,
                                pausedFolders: mine
                                    .where((f) => f.paused && !_autoPaused(f))
                                    .length,
                              ),
                        summary: mine == null
                            ? null
                            : syncSummary(
                                [for (final f in mine) _summaryInput(f)],
                                _devices,
                                thisDeviceName: _thisDeviceName,
                              ),
                      );
                    },
                  ),
                  if (_trashBanner != null)
                    _TrashQuotaBanner(
                      text: _trashBanner!,
                      onOpenTrash: () => context.go('/lixeira'),
                    ),
                  Expanded(
                    child: FutureBuilder<List<LvSyncFolder>>(
                      future: _future,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError) {
                          return PanelMessage(
                            icon: Icons.error_outline,
                            message: l10n.syncFoldersLoadFailed(
                              friendlyErrorMessage(snapshot.error!),
                            ),
                            details: '${snapshot.error}',
                            action: OutlinedButton(
                              onPressed: _reload,
                              child: Text(l10n.commonTryAgain),
                            ),
                          );
                        }
                        final all = snapshot.data ?? const [];
                        final colorScheme = Theme.of(context).colorScheme;
                        final folders = [
                          for (final f in all)
                            if (_here(f)) f,
                        ];
                        // The other half of the same list. It used to be a
                        // tab of its own, permanently empty for anyone with
                        // a single computer — and in a fresh install, where
                        // it matters most, it hid every folder behind a tab
                        // nobody had reason to click.
                        final elsewhere = foldersElsewhere(all, _localPaths);
                        if (folders.isEmpty && elsewhere.isEmpty) {
                          return PanelMessage(
                            icon: Icons.drive_folder_upload_outlined,
                            message: l10n.syncFoldersEmpty,
                            action: FilledButton.icon(
                              onPressed: _openNewFolderDialog,
                              icon: const Icon(Icons.add),
                              label: Text(l10n.syncFoldersEmptyAction),
                            ),
                          );
                        }
                        return ListView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          children: [
                            if (folders.isEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                                child: Text(
                                  l10n.syncFoldersNoneHereYet,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ),
                            for (final folder in folders)
                              _folderCard(folder, colorScheme),
                            if (elsewhere.isNotEmpty) ...[
                              // Open by default only when there is nothing
                              // here to read instead — otherwise a fresh
                              // install would show an empty screen with
                              // everything folded away, which is what
                              // folding the old tab in was meant to end.
                              _OtherDevicesHeader(
                                count: elsewhere.length,
                                open: _otherDevicesOpen ?? folders.isEmpty,
                                onToggle: () => setState(
                                  () => _otherDevicesOpen =
                                      !(_otherDevicesOpen ?? folders.isEmpty),
                                ),
                              ),
                              if (_otherDevicesOpen ?? folders.isEmpty)
                                for (final folder in elsewhere)
                                  _OtherDeviceRow(
                                    folder: folder,
                                    adopting: _adopting == folder.stFolderId,
                                    busy: _adopting != null,
                                    onSyncHere: () => _syncHere(folder),
                                  ),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _folderCard(LvSyncFolder folder, ColorScheme colorScheme) {
    final l10n = context.l10n;
    final visual = SyncStatusVisual.forFolder(
      colorScheme: colorScheme,
      paused: folder.paused,
      liveState: _stateFor(folder.stFolderId),
      diskMissing:
          folder.pausedReason == 'disk-missing' ||
          _diskMissing.contains(folder.stFolderId),
      quotaFull: _quotaFull(folder),
      conflicts: _conflicts[folder.stFolderId] ?? 0,
      fileErrors: _fileErrors(folder.stFolderId),
      unavailable: _unavailable.contains(folder.stFolderId),
      serverUnreachable: _serverConnected == false,
    );
    final isError =
        !folder.paused &&
        (_stateFor(folder.stFolderId) == 'error' ||
            _fileErrors(folder.stFolderId) > 0);
    final status = _status[folder.stFolderId];
    final stoppedHere = _localFolderError[folder.stFolderId];
    return _FolderCard(
      folder: folder,
      visual: visual,
      // A full quota is what to know about the
      // folder, before when it was last checked.
      activity: _quotaFull(folder)
          ? l10n.syncFoldersQuotaFull
          : stoppedHere != null
          ? l10n.syncFoldersStoppedHere(friendlySyncError(stoppedHere))
          : status == null
          ? ''
          : folderActivityLine(status),
      activityHint: status == null ? null : folderCheckedText(status),
      isError: isError,
      currentItem: _currentItem[folder.stFolderId],
      completionPct: _completion[folder.stFolderId],
      progress: _progress[folder.stFolderId],
      localPath: _localPaths[folder.stFolderId],
      conflicts: _conflicts[folder.stFolderId] ?? 0,
      ignoreRules: _ignoreRules[folder.id] ?? 0,
      localOnly: _localOnly[folder.stFolderId] ?? const [],
      onDemand: _onDemand?.stateOf(folder.stFolderId),
      onOnDemand: (action, path, refreshTree) =>
          _onDemandAction(folder, action, path, refreshTree),
      onToggleLocalOnly: (node, refreshTree) =>
          _toggleLocalOnly(folder, node, refreshTree),
      fetchTree: () {
        final client = ref.read(sessionProvider).client;
        if (client == null) {
          return Future.error(StateError('sessão não conectada'));
        }
        return SyncApi(client).folderTree(folder.id);
      },
      onToggleIgnore: (node, refreshTree) =>
          _toggleIgnore(folder, node, refreshTree),
      onDeleteNode: (node) => _deleteNode(folder, node),
      treeVersion: _treeVersion[folder.stFolderId] ?? 0,
      onAction: (action) => switch (action) {
        _FolderAction.openLocal => _openLocal(_localPaths[folder.stFolderId]),
        _FolderAction.conflicts => context.push(
          '/sincronizacao/conflitos',
          extra: folder,
        ),
        _FolderAction.versions => context.push(
          '/sincronizacao/versoes',
          extra: folder,
        ),
        _FolderAction.errors => context.push(
          '/sincronizacao/erros',
          extra: folder,
        ),
        _FolderAction.togglePause => _togglePaused(folder),
        _FolderAction.ignorePatterns => _openIgnorePatternsDialog(folder),
        _FolderAction.toggleOnDemand => _toggleOnDemand(folder),
        _FolderAction.stopHere => _confirmStopHere(folder),
        _FolderAction.delete => _confirmDelete(folder),
      },
    );
  }
}

extension on _SyncFoldersScreenState {
  /// Paused by the server (disk monitor or quota monitor), not the owner.
  bool _autoPaused(LvSyncFolder f) =>
      f.paused &&
      (f.pausedReason == 'disk-missing' || f.pausedReason == 'quota-exceeded');

  /// Held by the server's quota monitor (server/sync/quotamonitor.go):
  /// what this computer adds waits; deleting still works.
  bool _quotaFull(LvSyncFolder f) =>
      f.quotaHeld || (_status[f.stFolderId]?.quotaFull ?? false);

  LvFolderSummaryInput _summaryInput(LvSyncFolder f) => LvFolderSummaryInput(
    paused: f.paused,
    state: _stateFor(f.stFolderId),
    diskMissing:
        f.pausedReason == 'disk-missing' || _diskMissing.contains(f.stFolderId),
    quotaFull: _quotaFull(f),
    conflicts: _conflicts[f.stFolderId] ?? 0,
    fileErrors: _fileErrors(f.stFolderId),
  );
}

/// "~/Documentos/scripts" instead of "/home/bruno/Documentos/scripts".
String _tildePath(String path) {
  final home = Platform.environment['HOME'];
  if (home != null && home.isNotEmpty && path.startsWith(home)) {
    return '~${path.substring(home.length)}';
  }
  return path;
}

/// One fact about a folder: an icon plus its value, with the full meaning
/// ("Neste computador: …") as tooltip and for screen readers.
/// The Lixeira keeps the quota (nearly) full: says how much it holds, with
/// the way to it. Emptying stays a deliberate step on the Lixeira tab.
class _TrashQuotaBanner extends StatelessWidget {
  const _TrashQuotaBanner({required this.text, required this.onOpenTrash});

  final String text;
  final VoidCallback onOpenTrash;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
      ),
      child: Row(
        children: [
          Icon(
            Icons.delete_outline,
            size: 20,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onErrorContainer,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onOpenTrash,
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onErrorContainer,
            ),
            child: Text(context.l10n.syncFoldersOpenTrash),
          ),
        ],
      ),
    );
  }
}

/// Placeholders deleted here in a burst (more than 10 at once): nothing
/// was deleted on the server until the person says so.
class _PendingDeletes extends StatelessWidget {
  const _PendingDeletes({
    required this.count,
    required this.onConfirm,
    required this.onRestore,
  });

  final int count;
  final VoidCallback onConfirm;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber, color: colorScheme.onTertiaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.syncFoldersPendingDeletes('$count'),
              style: TextStyle(color: colorScheme.onTertiaryContainer),
            ),
          ),
          TextButton(
            onPressed: onRestore,
            child: Text(context.l10n.syncFoldersRestore),
          ),
          const SizedBox(width: 4),
          // Restaurar is the safe way out; the destructive one says so in
          // the error tone instead of the brand's.
          FilledButton(
            onPressed: onConfirm,
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.error,
              foregroundColor: colorScheme.onError,
            ),
            child: Text(context.l10n.syncFoldersDeleteOnServer),
          ),
        ],
      ),
    );
  }
}

class _FolderMeta extends StatelessWidget {
  const _FolderMeta({
    required this.icon,
    required this.label,
    required this.text,
    this.strong = false,
  });

  final IconData icon;
  final String label;
  final String text;

  /// Something to notice (a read-only folder): full-strength text.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '$label: $text',
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 500),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: strong
                  ? colorScheme.onSurface
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: strong
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                  fontWeight: strong ? FontWeight.w600 : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _FolderAction {
  openLocal,
  conflicts,
  versions,
  errors,
  togglePause,
  ignorePatterns,
  toggleOnDemand,
  stopHere,
  delete,
}

enum _TreeNodeAction {
  toggleIgnore,
  toggleLocalOnly,
  download,
  freeSpace,
  togglePin,
  reveal,
  versions,
  delete,
}

/// "Só baixar o que eu abrir" actions (see OnDemandService).
enum _OnDemandAction {
  download,
  freeSpace,
  pin,
  unpin,
  confirmDeletes,
  restoreDeleted,
}

/// Title row atop the folder list, carrying the page-level answer to "are
/// my files safe everywhere?" — the same summary the web shows
/// (syncSummary, shared in lv_api_client): the worst folder state wins,
/// and "Tudo em dia" only when a device was in touch in the last 24 h.
class _SyncFoldersHeader extends StatelessWidget {
  const _SyncFoldersHeader({
    required this.onRefresh,
    this.summary,
    this.places = '',
    this.allPaused = false,
    this.onTogglePauseAll,
  });

  final VoidCallback onRefresh;

  /// Every folder is paused (the button then offers to resume).
  final bool allPaused;

  /// Null hides the button (no folders yet).
  final VoidCallback? onTogglePauseAll;
  final LvSyncSummary? summary;

  /// See placesLine — shown under the headline instead of
  /// [LvSyncSummary.detail].
  final String places;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final summary = this.summary;
    final color = switch (summary?.tone) {
      LvSummaryTone.ok => colorScheme.secondary,
      LvSummaryTone.busy || LvSummaryTone.attention => colorScheme.tertiary,
      LvSummaryTone.error => colorScheme.error,
      LvSummaryTone.muted || null => colorScheme.onSurfaceVariant,
    };
    // Same icons as the web's SyncSummary.vue.
    final icon = switch (summary?.reason) {
      LvSummaryReason.diskMissing => Icons.usb_off,
      LvSummaryReason.quotaFull => Icons.storage,
      LvSummaryReason.errors => Icons.error,
      LvSummaryReason.conflicts => Icons.warning,
      LvSummaryReason.syncing => Icons.sync,
      LvSummaryReason.noFolders => Icons.cloud_off,
      LvSummaryReason.allPaused => Icons.pause_circle,
      LvSummaryReason.noDevices => Icons.devices_other,
      LvSummaryReason.staleDevices => Icons.update_disabled,
      LvSummaryReason.allGood => Icons.check_circle,
      LvSummaryReason.checking || null => Icons.sync,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 28, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    // Before the first answer: say it is being checked,
                    // not a neutral title that reads like a result.
                    summary?.headline ?? context.l10n.syncFoldersChecking,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (places.isNotEmpty)
                    Text(
                      places,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
          // Pause/resume everything from the window too — it used to live
          // only in the tray menu, which stock GNOME never shows.
          if (onTogglePauseAll != null)
            IconButton(
              icon: Icon(
                allPaused
                    ? Icons.play_circle_outline
                    : Icons.pause_circle_outline,
              ),
              tooltip: allPaused
                  ? context.l10n.syncFoldersResumeAll
                  : context.l10n.syncFoldersPauseAll,
              onPressed: onTogglePauseAll,
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.l10n.syncFoldersRefreshTooltip,
            onPressed: onRefresh,
          ),
        ],
      ),
    );
  }
}

/// One synced folder as a self-contained, expandable row — bigger status
/// icon, server path + mode + live state, and a single "..." menu for
/// actions (conflitos/versões/pausar/parar). Expanding the row itself
/// (an [ExpansionTile], not a separate screen) lazily loads and shows the
/// folder's real file tree — this app deliberately never navigates INTO a
/// folder to browse it; it only ever shows sync details and what's mapped,
/// per explicit user decision.
class _FolderCard extends StatefulWidget {
  const _FolderCard({
    required this.folder,
    required this.visual,
    required this.isError,
    required this.onAction,
    this.activity = '',
    this.activityHint,
    required this.fetchTree,
    required this.onToggleIgnore,
    required this.onDeleteNode,
    this.treeVersion = 0,
    this.currentItem,
    this.completionPct,
    this.progress,
    this.localPath,
    this.conflicts = 0,
    this.ignoreRules = 0,
    this.localOnly = const [],
    this.onToggleLocalOnly,
    this.onDemand,
    this.onOnDemand,
  });

  final LvSyncFolder folder;

  /// Set when the folder is in "Só baixar o que eu abrir" on this computer.
  final OnDemandState? onDemand;
  final Future<void> Function(
    _OnDemandAction action,
    String? path,
    VoidCallback refreshTree,
  )?
  onOnDemand;

  /// Rules in the folder's "Itens ignorados" — said on the card, so a
  /// folder that leaves things out doesn't read like one that syncs all.
  final int ignoreRules;

  /// This computer's own rules: subfolders left on the server.
  final List<String> localOnly;

  /// "Não baixar neste computador" / "Baixar neste computador".
  final Future<void> Function(LvSyncTreeNode node, VoidCallback refreshTree)?
  onToggleLocalOnly;

  /// Where this folder lives on THIS computer (the local engine's config);
  /// null until known. The card used to show only the server side, so
  /// nothing on screen confirmed the files were here, or led to them.
  final String? localPath;

  /// Conflicts waiting in this folder — a visible "Resolver conflitos"
  /// instead of only the ⋮ menu.
  final int conflicts;
  final SyncStatusVisual visual;
  final void Function(_FolderAction action) onAction;

  /// "Verificada há 3 minutos · última alteração há 2 dias" (see
  /// folderActivityLine); empty when nothing is known yet.
  final String activity;

  /// "Verificada há 3 minutos", on hover over [activity].
  final String? activityHint;

  /// Fetches this folder's real on-disk tree (GET
  /// /api/sync/folders/{id}/tree) — called at most once, the first time
  /// this card is expanded, not eagerly for every folder in the list.
  final Future<LvSyncTreeNode> Function() fetchTree;

  /// Right-click "Ignorar"/"Parar de ignorar" on a tree node — writes a
  /// `.stignore` line for that exact path (see
  /// _SyncFoldersScreenState._toggleIgnore).
  final Future<void> Function(LvSyncTreeNode node, VoidCallback refreshTree)
  onToggleIgnore;

  /// Right-click "Excluir" on a tree node; true when it was deleted.
  final Future<bool> Function(LvSyncTreeNode node) onDeleteNode;

  /// Changes when the folder settled on the server: an already loaded tree
  /// is read again.
  final int treeVersion;

  /// True when this folder's live state is "error" — controls both the
  /// "Ver detalhes do erro" link below and whether the same action is
  /// offered in the "..." menu. Reported by the user as hard to find when
  /// buried only in that menu, so it also gets this always-visible spot in
  /// the card body.
  final bool isError;

  /// Path of the file Syncthing is transferring right now for this folder,
  /// if any — from a live ItemStarted event, not part of the folder list
  /// response.
  final String? currentItem;

  /// Byte-level completion (0-100) for this folder's own local copy,
  /// polled from SyncthingLocalEngine.folderCompletion while [currentItem]
  /// is non-null — null until the first poll answers, in which case the
  /// bar below shows an indeterminate animation instead of a fixed value.
  final double? completionPct;

  /// What this transfer still lacks (TransferProgress); when known, the bar
  /// and its line follow it instead of [completionPct].
  final TransferProgress? progress;

  @override
  State<_FolderCard> createState() => _FolderCardState();
}

class _FolderCardState extends State<_FolderCard> {
  bool _expanded = false;

  /// The bar follows what this transfer still lacks when that is known;
  /// otherwise the folder's completion; otherwise it just moves.
  double? get _barValue {
    final p = widget.progress;
    if (p != null && p.hasData) return p.fraction;
    final pct = widget.completionPct;
    return pct == null ? null : pct / 100;
  }

  Future<LvSyncTreeNode>? _treeFuture;

  @override
  void didUpdateWidget(_FolderCard old) {
    super.didUpdateWidget(old);
    if (old.treeVersion != widget.treeVersion && _treeFuture != null) {
      _treeFuture = widget.fetchTree();
    }
  }

  void _onExpansionChanged(bool expanded) {
    setState(() {
      _expanded = expanded;
      _treeFuture ??= expanded ? widget.fetchTree() : null;
    });
  }

  /// The folder's actions — the ⋮ button and a right-click on the card
  /// open the same list. Problems first with their state on the right, the
  /// same items every time (Erros used to come and go while an empty
  /// Conflitos always led the list).
  List<PopupMenuEntry<_FolderAction>> _menuItems(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final alert = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.tertiary,
      fontWeight: FontWeight.w600,
    );
    final l10n = context.l10n;
    return [
      if (widget.localPath != null) ...[
        PopupMenuItem(
          value: _FolderAction.openLocal,
          child: ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(l10n.syncFoldersOpenLocal),
          ),
        ),
        const PopupMenuDivider(),
      ],
      if (!widget.folder.isShared)
        PopupMenuItem(
          value: _FolderAction.conflicts,
          child: ListTile(
            leading: const Icon(Icons.call_split),
            title: Text(l10n.syncFoldersMenuConflicts),
            trailing: Text(
              widget.conflicts > 0
                  ? '${widget.conflicts}'
                  : l10n.syncFoldersNone,
              style: widget.conflicts > 0 ? alert : muted,
            ),
          ),
        ),
      PopupMenuItem(
        value: _FolderAction.errors,
        child: ListTile(
          leading: const Icon(Icons.error_outline),
          title: Text(l10n.syncFoldersMenuErrors),
          trailing: Text(
            widget.isError ? l10n.syncFoldersHasErrors : l10n.syncFoldersNone,
            style: widget.isError
                ? alert?.copyWith(color: Theme.of(context).colorScheme.error)
                : muted,
          ),
        ),
      ),
      const PopupMenuDivider(),
      // Versions, ignore rules and pausing are the owner's to decide.
      if (!widget.folder.isShared) ...[
        PopupMenuItem(
          value: _FolderAction.versions,
          child: ListTile(
            leading: const Icon(Icons.history),
            title: Text(l10n.syncFoldersMenuVersions),
          ),
        ),
        PopupMenuItem(
          value: _FolderAction.ignorePatterns,
          child: ListTile(
            leading: const Icon(Icons.visibility_off_outlined),
            title: Text(l10n.syncFoldersIgnoredItems),
          ),
        ),
      ],
      if (widget.localPath != null &&
          widget.onOnDemand != null &&
          widget.folder.mode != LvSyncMode.receiveOnly)
        PopupMenuItem(
          value: _FolderAction.toggleOnDemand,
          child: ListTile(
            leading: Icon(
              widget.onDemand == null ? Icons.cloud_outlined : Icons.computer,
            ),
            title: Text(
              widget.onDemand == null
                  ? l10n.syncFoldersUseVirtual
                  : l10n.syncFoldersUseLocal,
            ),
          ),
        ),
      if (!widget.folder.isShared)
        PopupMenuItem(
          value: _FolderAction.togglePause,
          child: ListTile(
            leading: Icon(
              widget.folder.paused ? Icons.play_arrow : Icons.pause,
            ),
            title: Text(
              widget.folder.paused
                  ? l10n.syncFoldersResume
                  : l10n.syncFoldersPause,
            ),
          ),
        ),
      const PopupMenuDivider(),
      // Leaving this computer is an everyday action and keeps the everyday
      // tone: the folder stays in the account and comes back in the "other
      // devices" section below the list.
      PopupMenuItem(
        value: _FolderAction.stopHere,
        child: ListTile(
          leading: const Icon(Icons.phonelink_off),
          title: Text(l10n.syncFoldersStopHere),
        ),
      ),
      // Taking the folder out of the ACCOUNT is the one that reaches the
      // other devices, so it is set apart in the error tone — and it is
      // not offered at all for someone else's folder, which is not ours
      // to remove.
      if (!widget.folder.isShared)
        PopupMenuItem(
          value: _FolderAction.delete,
          child: ListTile(
            leading: Icon(
              Icons.link_off,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              l10n.syncFoldersRemoveSync,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
    ];
  }

  Future<void> _showContextMenu(Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final action = await showMenu<_FolderAction>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      constraints: const BoxConstraints(minWidth: 320),
      items: _menuItems(context),
    );
    if (action != null) widget.onAction(action);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final radius = BorderRadius.circular(AppTheme.radiusLarge);
    // Right-click anywhere on the card opens its menu; the tree rows inside
    // keep their own (the innermost detector wins).
    return GestureDetector(
      onSecondaryTapUp: (d) => _showContextMenu(d.globalPosition),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: radius,
        ),
        child: Theme(
          // ExpansionTile draws a top+bottom divider by default — this card
          // already has its own rounded boundary, so that line just looks
          // like a stray artifact cutting across it.
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          // The tile's ink needs a Material of its own above the card's
          // colored box, or Flutter reports (and hides) its splashes.
          child: Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              onExpansionChanged: _onExpansionChanged,
              visualDensity: VisualDensity.compact,
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              leading: SyncFolderIcon(
                visual: widget.visual,
                size: 52,
                virtual: widget.onDemand != null,
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.folder.label.isEmpty
                        ? widget.folder.path
                        : widget.folder.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  // Both ends of the folder and how they relate — the card's
                  // answer to "where are these files?".
                  Wrap(
                    spacing: 14,
                    runSpacing: 2,
                    children: [
                      if (widget.localPath != null)
                        _FolderMeta(
                          icon: Icons.computer,
                          label: l10n.syncFoldersOnThisComputer,
                          text: _tildePath(widget.localPath!),
                        ),
                      // A folder shared with me: like my own, only its
                      // icon says whose it is.
                      _FolderMeta(
                        icon: widget.folder.isShared
                            ? Icons.folder_shared_outlined
                            : Icons.dns_outlined,
                        label: l10n.syncFoldersOnServer,
                        text: widget.folder.path,
                      ),
                      // Whose it is and what I may do, in plain sight: a
                      // change made here to a "Pode ver" folder never
                      // reaches the server.
                      if (widget.folder.isShared)
                        _FolderMeta(
                          icon: widget.folder.canEdit
                              ? Icons.edit_outlined
                              : Icons.lock_outline,
                          label: widget.folder.canEdit
                              ? l10n.syncFoldersCanEditHint
                              : l10n.syncFoldersReadOnlyHint,
                          text: widget.folder.canEdit
                              ? l10n.syncFoldersCanEditFrom(
                                  widget.folder.ownerName ?? '',
                                )
                              : l10n.syncFoldersReadOnlyFrom(
                                  widget.folder.ownerName ?? '',
                                ),
                          strong: !widget.folder.canEdit,
                        ),
                      _FolderMeta(
                        icon: Icons.sync_alt,
                        label: l10n.syncFoldersMode,
                        text: widget.folder.mode.deviceLabel,
                      ),
                      if (widget.onDemand != null)
                        _FolderMeta(
                          icon: Icons.cloud_outlined,
                          label: l10n.syncFoldersVirtualHint,
                          text: l10n.syncFoldersVirtualFiles,
                        ),
                      if (widget.onDemand == null &&
                          localOnlyCount(widget.localOnly) > 0)
                        _FolderMeta(
                          icon: Icons.cloud_off_outlined,
                          label: l10n.syncFoldersNotDownloadedHere,
                          text: l10n.syncFoldersSubfoldersServerOnly(
                            localOnlyCount(widget.localOnly),
                          ),
                        ),
                      if (widget.ignoreRules > 0)
                        _FolderMeta(
                          icon: Icons.visibility_off_outlined,
                          label: l10n.syncFoldersIgnoreRules(
                            widget.ignoreRules,
                          ),
                          text: l10n.syncFoldersSomeNotSynced,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.visual.label,
                    // The folder's state is the line that matters most on the
                    // card: theme size (14), not a fixed 12.
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: widget.visual.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (widget.activity.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Builder(
                      builder: (context) {
                        final line = Text(
                          widget.activity,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        );
                        final hint = widget.activityHint;
                        return hint == null
                            ? line
                            : Tooltip(
                                message: hint,
                                waitDuration: const Duration(milliseconds: 500),
                                child: line,
                              );
                      },
                    ),
                  ],
                  if ((widget.onDemand?.pendingDeletes.length ?? 0) > 0) ...[
                    const SizedBox(height: 6),
                    _PendingDeletes(
                      count: widget.onDemand!.pendingDeletes.length,
                      onConfirm: () => widget.onOnDemand?.call(
                        _OnDemandAction.confirmDeletes,
                        null,
                        _refreshTree,
                      ),
                      onRestore: () => widget.onOnDemand?.call(
                        _OnDemandAction.restoreDeleted,
                        null,
                        _refreshTree,
                      ),
                    ),
                  ],
                  if (widget.isError || widget.conflicts > 0) ...[
                    const SizedBox(height: 6),
                    // Real buttons (focusable, ~36 px tall) for what needs
                    // the user, right where the problem is shown.
                    Wrap(
                      spacing: 8,
                      children: [
                        if (widget.isError)
                          TextButton.icon(
                            onPressed: () =>
                                widget.onAction(_FolderAction.errors),
                            style: TextButton.styleFrom(
                              foregroundColor: colorScheme.error,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            icon: const Icon(Icons.error_outline, size: 16),
                            label: Text(l10n.syncFoldersSeeErrorDetails),
                          ),
                        if (widget.conflicts > 0)
                          TextButton.icon(
                            onPressed: () =>
                                widget.onAction(_FolderAction.conflicts),
                            style: TextButton.styleFrom(
                              foregroundColor: colorScheme.tertiary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            icon: const Icon(Icons.call_split, size: 16),
                            label: Text(l10n.syncFoldersResolveConflicts),
                          ),
                      ],
                    ),
                  ],
                  if (widget.currentItem != null) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      child: LinearProgressIndicator(
                        value: _barValue,
                        minHeight: 3,
                        semanticsLabel: l10n.syncFoldersProgress,
                        semanticsValue: _barValue == null
                            ? null
                            : '${(_barValue! * 100).round()}%',
                        color: widget.visual.color,
                        backgroundColor: colorScheme.outlineVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (widget.progress?.hasData ?? false)
                      Text(
                        widget.progress!.describe(),
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurface),
                      ),
                    Text(
                      (widget.progress?.hasData ?? false) ||
                              widget.completionPct == null
                          ? displayItemPath(widget.currentItem!)
                          : '${widget.completionPct!.round()}% · '
                                '${displayItemPath(widget.currentItem!)}',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PopupMenuButton<_FolderAction>(
                    tooltip: l10n.syncFoldersMoreOptions,
                    icon: const Icon(Icons.more_vert),
                    // Wide enough for "Erros de sincronização" plus its state
                    // on one line.
                    constraints: const BoxConstraints(minWidth: 320),
                    onSelected: widget.onAction,
                    itemBuilder: _menuItems,
                  ),
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
              children: [_buildTreeSection(context)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTreeSection(BuildContext context) {
    if (_treeFuture == null) return const SizedBox.shrink();
    return FutureBuilder<LvSyncTreeNode>(
      future: _treeFuture,
      builder: (context, snapshot) {
        // A re-read (the folder settled, an item was deleted) keeps the
        // current list until the new one arrives: swapping it for a spinner
        // shrank the card and made the list jump.
        if (snapshot.connectionState != ConnectionState.done &&
            !snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              context.l10n.syncFoldersTreeFailed(
                friendlyErrorMessage(snapshot.error!),
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          );
        }
        final entries = snapshot.data?.entries ?? const [];
        if (entries.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(context.l10n.syncFoldersNoFiles),
          );
        }
        // When most of a folder is left out, the long dimmed list made the
        // eye work out what IS synced; say it once, with the way to change it.
        var files = 0, ignored = 0;
        void count(LvSyncTreeNode n) {
          if (!n.isDir) {
            files++;
            if (n.ignored) ignored++;
          }
          n.entries.forEach(count);
        }

        entries.forEach(count);
        final colorScheme = Theme.of(context).colorScheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ignored > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.visibility_off_outlined,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ignored == files
                            ? context.l10n.syncFoldersAllIgnored(files)
                            : context.l10n.syncFoldersSomeIgnored(
                                '$ignored',
                                '$files',
                              ),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          widget.onAction(_FolderAction.ignorePatterns),
                      child: Text(context.l10n.syncFoldersManage),
                    ),
                  ],
                ),
              ),
            for (final e in entries)
              _TreeNodeTile(
                e,
                onToggleIgnore: _handleToggleIgnore,
                onReveal: _revealNode,
                onDelete: _handleDelete,
                onVersions: widget.folder.isShared ? null : _showVersions,
                shared: widget.folder.isShared,
                canEdit: widget.folder.canEdit,
                localOnly: widget.localOnly,
                onToggleLocalOnly:
                    widget.onToggleLocalOnly == null || widget.onDemand != null
                    ? null
                    : (node) => widget.onToggleLocalOnly!(node, _refreshTree),
                onDemand: widget.onDemand,
                onOnDemand: widget.onOnDemand == null
                    ? null
                    : (action, path) =>
                          widget.onOnDemand!(action, path, _refreshTree),
              ),
          ],
        );
      },
    );
  }

  void _refreshTree() {
    if (!mounted) return;
    // Block body: an arrow returning the assigned Future makes setState()
    // throw (see sync_errors_screen.dart's _reload).
    setState(() {
      _treeFuture = widget.fetchTree();
    });
  }

  /// Null when there is nothing on this computer to show: no local folder
  /// known, or the item is ignored here.
  Future<void> Function(LvSyncTreeNode node)? get _revealNode {
    final root = widget.localPath;
    if (root == null) return null;
    return (node) async {
      final onDemand = widget.onDemand;
      final notHere =
          onDemand != null &&
          !node.isDir &&
          !onDemand.isHere(node.path.replaceFirst(RegExp('^/'), ''));
      final ok = await revealPath(
        notHere ? '$root${node.path}$placeholderSuffix' : '$root${node.path}',
      );
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.syncFoldersRevealFailed)),
        );
      }
    };
  }

  Future<void> _showVersions(LvSyncTreeNode node) async {
    await context.push(
      '/sincronizacao/versoes',
      extra: (folder: widget.folder, file: node.path),
    );
  }

  Future<void> _handleDelete(LvSyncTreeNode node) async {
    if (await widget.onDeleteNode(node)) _refreshTree();
  }

  Future<void> _handleToggleIgnore(LvSyncTreeNode node) async {
    await widget.onToggleIgnore(node, _refreshTree);
    // The patterns changed server-side — refetch so the tree reflects the
    // new ignored/not-ignored state instead of going stale until the next
    // full collapse/expand.
    _refreshTree();
  }
}

/// One node (file or directory) in a folder's real, on-disk tree — no
/// checkbox anywhere (explicit user decision: this app shows what's being
/// synced, it doesn't browse it), but right-clicking one offers
/// "Ignorar"/"Parar de ignorar" for that exact path. An `ignored` entry
/// (already excluded by the folder's `.stignore` patterns) renders dimmed
/// with a small "eye-off" badge, rather than being hidden.
class _TreeNodeTile extends StatelessWidget {
  const _TreeNodeTile(
    this.node, {
    required this.onToggleIgnore,
    required this.onDelete,
    this.onReveal,
    this.onVersions,
    this.localOnly = const [],
    this.onToggleLocalOnly,
    this.onDemand,
    this.onOnDemand,
    this.shared = false,
    this.canEdit = true,
  });

  final LvSyncTreeNode node;

  /// In a folder someone shared with me: its ignore rules are the owner's,
  /// and deleting needs "Pode editar".
  final bool shared;
  final bool canEdit;

  /// The folder's "Só baixar o que eu abrir" state, null when off.
  final OnDemandState? onDemand;
  final Future<void> Function(_OnDemandAction action, String path)? onOnDemand;

  String get _rel => node.path.replaceFirst(RegExp('^/'), '');

  /// A file kept only on the server (a placeholder here).
  bool get _notHere =>
      onDemand != null && !node.isDir && !onDemand!.isHere(_rel);

  bool get _pinned => onDemand?.pinned.contains(_rel) ?? false;

  /// Under a pinned folder: changed there, not here.
  bool get _pinnedByParent => (onDemand?.isPinned(_rel) ?? false) && !_pinned;

  /// This computer's own rules (subfolders left on the server).
  final List<String> localOnly;
  final Future<void> Function(LvSyncTreeNode node)? onToggleLocalOnly;

  bool get _onlyOnServer =>
      _notHere || isLocalOnlyExcluded(node.path, localOnly);

  /// Under an excluded parent: changed on the parent, not here.
  bool get _excludedByParent => _onlyOnServer && !localOnly.contains(node.path);

  /// "Versões anteriores" of a file — the versions screen, filtered to it.
  final Future<void> Function(LvSyncTreeNode node)? onVersions;
  final Future<void> Function(LvSyncTreeNode node) onToggleIgnore;

  /// "Mostrar na pasta" — null when there is no local folder to show.
  final Future<void> Function(LvSyncTreeNode node)? onReveal;

  /// "Excluir" — to the Lixeira, after asking.
  final Future<void> Function(LvSyncTreeNode node) onDelete;

  /// Opens the same menu from the row's ⋮ button — the keyboard and screen
  /// reader path; right-click was the only way to ignore a file before.
  Future<void> _showMenuFromButton(BuildContext buttonContext) {
    final box = buttonContext.findRenderObject() as RenderBox;
    return _showContextMenu(
      buttonContext,
      box.localToGlobal(box.size.bottomLeft(Offset.zero)),
    );
  }

  Widget _menuButton() => Builder(
    builder: (buttonContext) => IconButton(
      icon: const Icon(Icons.more_vert, size: 18),
      tooltip: node.ignored
          ? buttonContext.l10n.syncFoldersNodeOptionsIgnored(node.name)
          : buttonContext.l10n.syncFoldersNodeOptions(node.name),
      visualDensity: VisualDensity.compact,
      onPressed: () => _showMenuFromButton(buttonContext),
    ),
  );

  /// A small group title inside the menu (not selectable).
  PopupMenuItem<_TreeNodeAction> _menuHeader(
    BuildContext context,
    String text,
  ) => PopupMenuItem(
    enabled: false,
    height: 28,
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final overlayBox =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final l10n = context.l10n;
    // Where the files are kept on this computer — never reaches the server
    // or the other devices.
    final here = <PopupMenuEntry<_TreeNodeAction>>[
      if (onDemand != null && onOnDemand != null && !node.ignored) ...[
        if (!node.isDir && _notHere)
          PopupMenuItem(
            value: _TreeNodeAction.download,
            child: ListTile(
              leading: const Icon(Icons.cloud_download_outlined),
              title: Text(l10n.syncFoldersDownloadHere),
            ),
          ),
        if (node.isDir)
          PopupMenuItem(
            value: _TreeNodeAction.togglePin,
            enabled: !_pinnedByParent,
            child: ListTile(
              leading: Icon(_pinned ? Icons.push_pin : Icons.push_pin_outlined),
              title: Text(
                _pinned ? l10n.syncFoldersUnpin : l10n.syncFoldersPin,
              ),
              subtitle: Text(
                _pinnedByParent
                    ? l10n.syncFoldersPinnedByParent
                    : _pinned
                    ? l10n.syncFoldersUnpinHint
                    : l10n.syncFoldersPinHint,
              ),
            ),
          ),
        if (node.isDir || !_notHere)
          PopupMenuItem(
            value: _TreeNodeAction.freeSpace,
            child: ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: Text(l10n.syncFoldersFreeSpace),
              subtitle: Text(
                node.isDir
                    ? l10n.syncFoldersFreeSpaceFolderHint
                    : l10n.syncFoldersFreeSpaceFileHint,
              ),
            ),
          ),
      ],
      // A subfolder kept on the server and the other devices but not
      // downloaded here — this computer's choice, not the server's.
      if (node.isDir && !node.ignored && onToggleLocalOnly != null)
        PopupMenuItem(
          value: _TreeNodeAction.toggleLocalOnly,
          enabled: !_excludedByParent,
          child: ListTile(
            leading: Icon(
              _onlyOnServer
                  ? Icons.cloud_download_outlined
                  : Icons.cloud_off_outlined,
            ),
            title: Text(
              _onlyOnServer
                  ? l10n.syncFoldersDownloadHere
                  : l10n.syncFoldersDontDownloadHere,
            ),
            subtitle: Text(
              _excludedByParent
                  ? l10n.syncFoldersExcludedByParent
                  : _onlyOnServer
                  ? l10n.syncFoldersDownloadHereHint
                  : l10n.syncFoldersDontDownloadHereHint,
            ),
          ),
        ),
    ];
    final action = await showMenu<_TreeNodeAction>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlayBox.size,
      ),
      // No open/close fade — per direct feedback, plus the animated route
      // was swallowing scroll input over the tree for the duration of its
      // transition, reading as "can't scroll while this menu is up".
      popUpAnimationStyle: AnimationStyle(
        duration: Duration.zero,
        reverseDuration: Duration.zero,
      ),
      // Room for the subtitles that tell the groups apart.
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 400),
      items: [
        PopupMenuItem(
          value: _TreeNodeAction.reveal,
          // An ignored item is not on this computer.
          enabled:
              onReveal != null && !node.ignored && (_notHere || !_onlyOnServer),
          child: ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(l10n.syncFoldersReveal),
          ),
        ),
        if (!node.isDir && onVersions != null)
          PopupMenuItem(
            value: _TreeNodeAction.versions,
            child: ListTile(
              leading: const Icon(Icons.history),
              title: Text(l10n.syncFoldersMenuVersions),
            ),
          ),
        // Two groups that look alike but reach differently: what stays on
        // this computer, and what syncs nowhere (Ignorar). Said in each
        // item's subtitle so "save space" is never picked as Ignorar.
        if (here.isNotEmpty) ...[
          const PopupMenuDivider(),
          _menuHeader(context, l10n.syncFoldersOnThisComputer),
          ...here,
        ],
        if (!shared) ...[
          const PopupMenuDivider(),
          _menuHeader(context, l10n.syncFoldersOnAllDevices),
          PopupMenuItem(
            value: _TreeNodeAction.toggleIgnore,
            child: ListTile(
              leading: Icon(
                node.ignored
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              title: Text(
                node.ignored
                    ? l10n.syncFoldersUnignore
                    : l10n.syncFoldersIgnore,
              ),
              subtitle: Text(
                node.ignored
                    ? l10n.syncFoldersUnignoreHint
                    : l10n.syncFoldersIgnoreHint,
              ),
            ),
          ),
        ],
        const PopupMenuDivider(),
        if (canEdit)
          PopupMenuItem(
            value: _TreeNodeAction.delete,
            child: ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.syncFoldersMoveToTrash),
            ),
          ),
      ],
    );
    switch (action) {
      case _TreeNodeAction.toggleIgnore:
        await onToggleIgnore(node);
      case _TreeNodeAction.toggleLocalOnly:
        await onToggleLocalOnly?.call(node);
      case _TreeNodeAction.download:
        await onOnDemand?.call(_OnDemandAction.download, _rel);
      case _TreeNodeAction.freeSpace:
        await onOnDemand?.call(_OnDemandAction.freeSpace, _rel);
      case _TreeNodeAction.togglePin:
        await onOnDemand?.call(
          _pinned ? _OnDemandAction.unpin : _OnDemandAction.pin,
          _rel,
        );
      case _TreeNodeAction.reveal:
        await onReveal?.call(node);
      case _TreeNodeAction.versions:
        await onVersions?.call(node);
      case _TreeNodeAction.delete:
        await onDelete(node);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // A dimmed (reduced-alpha) foreground rather than a whole-subtree
    // Opacity widget: the backend already propagates `ignored` to every
    // descendant of an ignored directory, so each node's own color decision
    // is already correct without needing to nest an Opacity per ancestor.
    final fg = node.ignored
        // Muted but legible: the old 55% alpha measured 2.7:1. The eye-off
        // icon before the name is what says "ignored"; the tone only recedes.
        ? colorScheme.onSurfaceVariant
        : colorScheme.onSurface;

    final leadingIcon = node.isDir
        ? Icons.folder
        : Icons.insert_drive_file_outlined;
    final leading = Icon(
      leadingIcon,
      color: node.ignored
          ? fg
          : node.isDir
          ? folderTint(colorScheme)
          : colorScheme.primary,
    );
    // An eye-off right before the name — the old 12 px badge on the corner
    // of the type icon was easy to miss next to a merely grey row.
    final name = Row(
      children: [
        if (node.ignored) ...[
          Icon(
            Icons.visibility_off_outlined,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            node.name,
            style: TextStyle(color: fg),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (_pinned && !node.ignored) ...[
          const SizedBox(width: 8),
          Icon(Icons.push_pin, size: 14, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 3),
          Text(
            context.l10n.syncFoldersAlwaysHere,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
        // Said in words: kept on the server, not downloaded here.
        if (_onlyOnServer && !node.ignored) ...[
          const SizedBox(width: 8),
          Icon(
            // Virtual (opens with a double click) or not kept here at all.
            _notHere ? Icons.cloud_outlined : Icons.cloud_off_outlined,
            size: 14,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 3),
          Text(
            context.l10n.syncFoldersServerOnly,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );

    if (!node.isDir) {
      // A click opens the same menu, where it landed — which also gives the
      // row the hover highlight subfolders have (Material only paints it on
      // something clickable). Listener, not a tap recognizer: it never
      // competes with the row's own tap.
      Offset? clickedAt;
      return Listener(
        onPointerDown: (e) => clickedAt = e.position,
        child: GestureDetector(
          onSecondaryTapUp: (details) =>
              _showContextMenu(context, details.globalPosition),
          child: ListTile(
            dense: true,
            onTap: () {
              final box = context.findRenderObject() as RenderBox;
              _showContextMenu(
                context,
                clickedAt ??
                    box.localToGlobal(box.size.centerLeft(Offset.zero)),
              );
            },
            leading: leading,
            title: name,
            // Said in words too, not only by the icon.
            subtitle: Text(
              [
                if (node.ignored) context.l10n.syncFoldersIgnored,
                if (node.size != null) formatFileSize(node.size!),
              ].join(' · '),
            ),
            trailing: _menuButton(),
          ),
        ),
      );
    }

    return GestureDetector(
      onSecondaryTapUp: (details) =>
          _showContextMenu(context, details.globalPosition),
      child: ExpansionTile(
        dense: true,
        leading: leading,
        title: Row(
          children: [
            Expanded(child: name),
            _menuButton(),
          ],
        ),
        subtitle: Text(
          [
            if (node.ignored) context.l10n.syncFoldersIgnored,
            formatFileSize(node.totalSize),
          ].join(' · '),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Column(
              children: [
                for (final e in node.entries)
                  _TreeNodeTile(
                    e,
                    onToggleIgnore: onToggleIgnore,
                    onReveal: onReveal,
                    onDelete: onDelete,
                    onVersions: onVersions,
                    localOnly: localOnly,
                    onToggleLocalOnly: onToggleLocalOnly,
                    onDemand: onDemand,
                    onOnDemand: onOnDemand,
                    shared: shared,
                    canEdit: canEdit,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Edits a folder's `.stignore` patterns — one glob per line, the same
/// format Syncthing itself uses, so a pattern copied from a real
/// `.stignore` file (or the Syncthing GUI on another device) works here
/// unchanged.
class _IgnorePatternsDialog extends StatefulWidget {
  const _IgnorePatternsDialog({required this.client, required this.folderId});

  final LvApiClient client;
  final String folderId;

  @override
  State<_IgnorePatternsDialog> createState() => _IgnorePatternsDialogState();
}

class _IgnorePatternsDialogState extends State<_IgnorePatternsDialog> {
  final _controller = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  SyncApi get _api => SyncApi(widget.client);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final patterns = await _api.listIgnorePatterns(widget.folderId);
      if (!mounted) return;
      setState(() {
        _controller.text = patterns.join('\n');
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e);
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    final patterns = _controller.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _api.setIgnorePatterns(widget.folderId, patterns);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    return AlertDialog(
      title: DialogIconTitle(
        icon: Icons.visibility_off_outlined,
        text: l10n.syncFoldersIgnoredItems,
        color: colorScheme.primary,
      ),
      content: SizedBox(
        width: 420,
        child: _loading
            ? const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.syncFoldersIgnoreHelp,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _controller,
                    maxLines: 8,
                    style: const TextStyle(fontFamily: LvTheme.monoFamily),
                    decoration: const InputDecoration(
                      hintText: '*.tmp\nnode_modules',
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: TextStyle(color: colorScheme.error)),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _loading || _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n.syncFoldersSave),
        ),
      ],
    );
  }
}

/// Divides the folders this computer keeps from the ones the account has
/// somewhere else. Shown only when there is a second half to divide, and
/// clickable: the list below it folds away, because on a computer that
/// syncs a lot this section is the part you are not looking at.
class _OtherDevicesHeader extends StatelessWidget {
  const _OtherDevicesHeader({
    required this.count,
    required this.open,
    required this.onToggle,
  });

  final int count;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      // The gap that separates this section from the cards above belongs
      // OUTSIDE the clickable area: inside it the highlight swallowed the
      // 20 px of air and the row sat low in its own box.
      padding: const EdgeInsets.only(top: 16),
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.cloud_outlined, size: 18, color: colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.otherDevicesTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '$count',
                style: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One folder the account has, but not this computer — with the one action
/// the cards above cannot offer: bring it here.
class _OtherDeviceRow extends StatelessWidget {
  const _OtherDeviceRow({
    required this.folder,
    required this.adopting,
    required this.busy,
    required this.onSyncHere,
  });

  final LvSyncFolder folder;
  final bool adopting;
  final bool busy;
  final VoidCallback onSyncHere;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final name = folder.label.isEmpty ? folder.path : folder.label;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      leading: Icon(
        folder.isShared ? Icons.folder_shared_outlined : Icons.cloud_outlined,
        size: 32,
        color: colorScheme.onSurfaceVariant,
      ),
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Never "no seu notebook": the server keeps folders and paired
          // devices as unrelated lists, so the device is not knowable here.
          Text(
            notOnThisDevice(l10n.newFolderThisDevice),
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            [
              folder.path,
              folder.mode.deviceLabel,
              if (folder.isShared)
                folder.canEdit
                    ? l10n.syncFoldersCanEditFrom(folder.ownerName ?? '')
                    : l10n.syncFoldersReadOnlyFrom(folder.ownerName ?? ''),
            ].join(' · '),
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      trailing: adopting
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : FilledButton.tonal(
              onPressed: busy ? null : onSyncHere,
              child: Text(syncHereAction(l10n.newFolderThisDevice)),
            ),
    );
  }
}
