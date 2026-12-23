import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../sync/polling_sync_engine.dart';
import '../sync/link_decision.dart';
import '../sync/storage_access.dart';
import '../sync/sync_state_store.dart' show SyncFolderState;
import '../widgets/app_drawer.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/share_banner.dart';
import '../widgets/sync_status_icon.dart';
import '../widgets/update_banner.dart';
import '../sync/sync_activity.dart';
import '../sync/sync_coordinator.dart';
import '../sync/transfer_service.dart';
import 'folder_conflicts_screen.dart';
import 'folder_versions_screen.dart';
import 'folders_shared.dart';
import 'ignored_items.dart';
import 'server_folder_picker.dart';

/// The app's home: the folders this phone syncs, and nothing else. Tapping
/// one opens its files as they are on the phone — no download, works with no
/// network. What the account has elsewhere lives in SyncFoldersScreen, and
/// the whole server is a separate place (ServerFilesScreen): each screen
/// answers one question, which is what the right-hand ⋮ menu never did.
class FilesScreen extends ConsumerStatefulWidget {
  const FilesScreen({super.key});

  @override
  ConsumerState<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends ConsumerState<FilesScreen> {
  Future<FoldersAndStates>? _future;
  bool _syncingAll = false;

  /// The folder a "Sincronizar agora" is running for.
  String? _syncingId;

  /// "A Lixeira ocupa… da sua cota" while it keeps a nearly full quota —
  /// same text as the desktop (trashQuotaBannerText).
  String? _trashBanner;

  @override
  void initState() {
    super.initState();
    _activity = ref.read(sessionProvider).syncCoordinator?.activity;
    _activity?.addListener(_activityChanged);
    _reload();
    _lifecycle = AppLifecycleListener(onResume: _refreshList);
    _poll = Timer.periodic(const Duration(minutes: 1), (_) => _refreshList());
  }

  late final AppLifecycleListener _lifecycle;
  late final Timer _poll;

  @override
  void dispose() {
    _activity?.removeListener(_activityChanged);
    _lifecycle.dispose();
    _poll.cancel();
    super.dispose();
  }

  SyncActivity? _activity;
  Set<String> _active = const {};

  /// A folder finished, here or in the background: its badge changed.
  void _activityChanged() {
    if (!mounted) return;
    final now = _activity!.value.keys.toSet();
    final finished = _active.difference(now).isNotEmpty;
    _active = now;
    if (finished) unawaited(_refreshStates());
  }

  /// Only the badges: [_reload] would blink the whole list.
  Future<void> _refreshStates() async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    final shown = _future;
    final loaded = await shown?.catchError(
      (Object _) => (const <LvSyncFolder>[], const <String, SyncFolderState>{}),
    );
    if (coordinator == null || loaded == null) return;
    final states = await coordinator.loadStates();
    // Reloaded meanwhile: putting the old list back would keep the address a
    // folder had before it was renamed on the server.
    if (!mounted || _future != shown) return;
    setState(() {
      _future = SynchronousFuture<FoldersAndStates>((loaded.$1, states));
    });
  }

  /// [_reload] without the blink, and keeping the list when offline: a folder
  /// renamed on the server shows its new address by itself.
  Future<void> _refreshList() async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final shown = _future;
    try {
      final loaded = await _loadFoldersAndStates(client);
      if (!mounted || _future != shown) return;
      setState(() {
        _future = SynchronousFuture<FoldersAndStates>(loaded);
      });
    } catch (_) {
      // The next one tries again.
    }
  }

  Future<FoldersAndStates> _loadFoldersAndStates(LvApiClient client) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    final folders = await SyncApi(client).listFolders(includeShared: true);
    final states = await coordinator?.loadStates() ?? {};
    return (folders, states);
  }

  void _reload() {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    // Must be a block body: an arrow body's implicit return would be the
    // Future the assignment evaluates to, and setState asserts its callback
    // returns void (it doesn't await one — this only reassigns the field
    // setState itself schedules a rebuild for; FutureBuilder does the wait).
    setState(() {
      _future = _loadFoldersAndStates(client);
    });
    _refreshTrashBanner(client);
  }

  Future<void> _refresh() async {
    _reload();
    try {
      await _future;
    } catch (_) {
      // The list shows the error.
    }
  }

  Future<void> _refreshTrashBanner(LvApiClient client) async {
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

  void _snack(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  /// The folders as the server has them now: one may have been renamed there
  /// since [shown] was loaded. Without a connection, [shown].
  Future<List<LvSyncFolder>> _current(
    SyncCoordinator coordinator,
    List<LvSyncFolder> shown,
  ) async {
    try {
      return await coordinator.syncApi.listFolders(includeShared: true);
    } catch (_) {
      return shown;
    }
  }

  Future<void> _syncNow(LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null || _syncingId != null) return;
    setState(() => _syncingId = folder.id);
    try {
      final now = await _current(coordinator, [folder]);
      final summary = await coordinator.syncFolder(
        now.firstWhere((f) => f.id == folder.id, orElse: () => folder),
      );
      if (!mounted || summary == null) return;
      _snack(
        context.l10n.syncFolderResult(folderName(folder), _describe(summary)),
      );
    } on StorageAccessDenied catch (e) {
      if (!mounted) return;
      _snack(
        context.l10n.syncFolderDenied(folderName(folder), e.toString()),
        action: SnackBarAction(
          label: context.l10n.commonAllow,
          onPressed: () async {
            if (await StorageAccess.ensure(context)) _syncNow(folder);
          },
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _snack(
        context.l10n.syncFolderFailed(
          folderName(folder),
          e is IgnoreRulesUnsupported ? '$e' : friendlyErrorMessage(e),
        ),
      );
    } finally {
      if (mounted) setState(() => _syncingId = null);
      // Refreshes the badge either way — syncFolder records a real outcome
      // (success or failure) even when it throws, see SyncCoordinator.
      _reload();
    }
  }

  Future<void> _syncAllNow() async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    final shown = (await _future)?.$1;
    if (coordinator == null || shown == null) return;
    setState(() => _syncingAll = true);
    try {
      final folders = await _current(coordinator, shown);
      final results = await coordinator.syncAll(folders);
      if (!mounted) return;
      final problem = _problem(folders, results);
      if (problem != null) return _snack(problem);
      final total = results.values.fold<int>(
        0,
        (sum, s) => sum + s.uploaded + s.downloaded,
      );
      _snack(
        total == 0
            ? context.l10n.syncAllDoneNothing
            : context.l10n.syncAllDone(total),
      );
    } catch (e) {
      if (!mounted) return;
      _snack(context.l10n.syncAllFailed(friendlyErrorMessage(e)));
    } finally {
      if (mounted) setState(() => _syncingAll = false);
      _reload();
    }
  }

  /// What went wrong in a pass over every folder, naming them; null when
  /// nothing did. ("Já estava tudo em dia" used to be said over a failure.)
  String? _problem(
    List<LvSyncFolder> folders,
    Map<String, SyncSummary> results,
  ) {
    if (results.values.any((s) => s.offline)) return context.l10n.syncOffline;
    final bad = [
      for (final f in folders)
        if (results[f.id] case final s? when s.failed > 0 || s.warning != null)
          (folderName(f), s.warning ?? s.failureReason ?? ''),
    ];
    if (bad.isEmpty) return null;
    return context.l10n.syncAllProblem(
      bad.map((b) => b.$1).join(', '),
      bad.first.$2,
    );
  }

  String _describe(SyncSummary summary) {
    if (summary.offline) return context.l10n.syncOffline;
    if (summary.warning != null) return summary.warning!;
    final l10n = context.l10n;
    final parts = <String>[
      if (summary.uploaded > 0) l10n.syncSummaryUploaded(summary.uploaded),
      if (summary.downloaded > 0)
        l10n.syncSummaryDownloaded(summary.downloaded),
      if (summary.deletedLocally > 0)
        l10n.syncSummaryDeletedLocally(summary.deletedLocally),
      if (summary.deletedRemotely > 0)
        l10n.syncSummaryDeletedRemotely(summary.deletedRemotely),
      if (summary.conflicts > 0) l10n.syncSummaryConflicts(summary.conflicts),
      if (summary.failed > 0) l10n.syncSummaryFailed(summary.failed),
    ];
    return parts.isEmpty ? l10n.syncSummaryNothing : '${parts.join(', ')}.';
  }

  Future<void> _togglePaused(LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    try {
      await coordinator.setFolderPaused(folder.id, !folder.paused);
      _reload();
    } catch (e) {
      if (!mounted) return;
      _snack(
        folder.paused
            ? context.l10n.syncResumeFailed(
                folderName(folder),
                friendlyErrorMessage(e),
              )
            : context.l10n.syncPauseFailed(
                folderName(folder),
                friendlyErrorMessage(e),
              ),
      );
    }
  }

  /// Stops syncing here and nothing else: the folder goes back to
  /// Sincronização, where it can be taken again. Distinct from
  /// [_confirmRemove], which takes it out of the account — the old single
  /// "Parar de sincronizar" meant the second one and read like the first.
  Future<void> _confirmStopHere(LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.phoneStopHereTitle),
        content: Text(context.l10n.phoneStopHereMessage(folderName(folder))),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.phoneStopHereConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await coordinator.unlinkLocalFolder(folder.id);
    if (!mounted) return;
    _snack(context.l10n.phoneStopHereDone(folderName(folder)));
    _reload();
  }

  Future<void> _confirmRemove(LvSyncFolder folder) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.syncStopTitle),
        content: Text(context.l10n.syncStopMessage(folderName(folder))),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.syncStop),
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
      _snack(
        context.l10n.syncStopFailed(
          folderName(folder),
          friendlyErrorMessage(e),
        ),
      );
    }
  }

  Future<void> _openNewFolderDialog({
    String? initialLocalDir,
    String initialLabel = '',
    String initialServerPath = '',
    LvSyncMode initialMode = LvSyncMode.bidirectional,
    String initialIgnored = '',
  }) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;

    // Any phone folder — the camera's included — needs "Acesso a todos os
    // arquivos"; without it only plain folders (Download, Documents) work,
    // so the picker still opens either way.
    if (initialLocalDir == null) await StorageAccess.ensure(context);
    if (!mounted) return;
    final localDir =
        initialLocalDir ??
        await FilePicker.getDirectoryPath(
          dialogTitle: context.l10n.syncPickFolderTitle,
        );
    if (localDir == null || !mounted) return;

    // Creating a NEW server folder over a phone folder that is already
    // synced mixes two folders into one. Never a resume here — this path
    // makes a folder on the server, so there is nothing to pick up — just
    // a warning. decideLink's own folderId is a sentinel: no existing
    // folder is being linked.
    final decision = decideLink(
      folderId: '',
      localPath: localDir,
      marker: coordinator.inspectLocalFolder(localDir),
      states: await coordinator.loadStates(),
      serverUrl: ref.read(sessionProvider).client?.baseUrl,
    );
    if (!mounted) return;
    if (decision is LinkNested) {
      await showNestedRefusal(context, decision);
      return;
    }
    if (decision is LinkInUseHere || decision is LinkMarkedForOther) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded),
          title: Text(context.l10n.syncFolderInUseTitle),
          content: Text(
            context.l10n.syncFolderInUseMessage(
              context.l10n.syncFolderOtherName,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.l10n.syncLinkAnyway),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }

    final client = ref.read(sessionProvider).client;
    final loaded = await _future?.then<FoldersAndStates?>(
      (l) => l,
      onError: (Object _) => null,
    );
    if (client == null || !mounted) return;
    final result = await showDialog<_NewFolderFormResult>(
      context: context,
      builder: (context) => _NewFolderDialog(
        localPath: localDir,
        files: FilesApi(client),
        // The server refuses an overlap anyway; this says so before.
        synced: {for (final f in loaded?.$1 ?? []) normalizeServerPath(f.path)},
        initialLabel: initialLabel,
        initialServerPath: initialServerPath,
        initialMode: initialMode,
        initialIgnored: initialIgnored,
      ),
    );
    if (result == null || !mounted) return;

    try {
      final folder = await coordinator.createFolder(
        label: result.label,
        serverPath: result.serverPath,
        mode: result.mode,
        localPath: localDir,
        ignorePatterns: ignoredLines(result.ignored),
      );
      if (!mounted) return;
      // A primeira passada sai daqui, não só quando alguém toca em
      // "Sincronizar agora": o selo lê `lastSyncAt`, que fica null até uma
      // passada rodar de verdade, e a pasta recém-criada parecia travada em
      // "Aguardando a primeira sincronização" (visto num celular de
      // verdade). O fluxo de adotar pasta já fazia isso. _syncNow cuida do
      // spinner, do aviso de erro, do pedido de permissão de armazenamento
      // e do _reload no fim.
      await _syncNow(folder);
    } catch (e) {
      if (!mounted) return;
      // What was typed is kept: "Tentar de novo" reopens the form filled.
      _snack(
        context.l10n.syncCreateFailed(friendlyErrorMessage(e)),
        action: SnackBarAction(
          label: context.l10n.commonRetry,
          onPressed: () => _openNewFolderDialog(
            initialLocalDir: localDir,
            initialLabel: result.label,
            initialServerPath: result.serverPath,
            initialMode: result.mode,
            initialIgnored: result.ignored,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: const AppDrawer(current: '/arquivos'),
      appBar: FbSyncAppBar(
        leading: const OpenDrawerButton(),
        title: context.l10n.phoneTitle,
        actions: [
          IconButton(
            icon: _syncingAll
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            tooltip: context.l10n.syncAllNow,
            onPressed: _syncingAll ? null : _syncAllNow,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewFolderDialog,
        icon: const Icon(Icons.add),
        label: Text(context.l10n.syncNewFolder),
        tooltip: context.l10n.syncNewFolderTooltip,
      ),
      body: Column(
        children: [
          const UpdateBanner(),
          const ShareBanner(),
          if (_trashBanner != null)
            TrashQuotaBanner(
              text: _trashBanner!,
              onOpenTrash: () => context.go('/lixeira'),
            ),
          Expanded(
            child: FutureBuilder<FoldersAndStates>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return EmptyMessage(
                    icon: Icons.cloud_off,
                    text: context.l10n.syncLoadFailed(
                      friendlyErrorMessage(snapshot.error!),
                    ),
                    action: OutlinedButton(
                      onPressed: _reload,
                      child: Text(context.l10n.commonRetry),
                    ),
                  );
                }
                final (all, states) =
                    snapshot.data ?? (const <LvSyncFolder>[], const {});
                // The whole screen in one line: what this phone syncs.
                final folders = [
                  for (final f in all)
                    if (states.containsKey(f.id)) f,
                ];
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: folders.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 80),
                            EmptyMessage(
                              icon: Icons.folder_off_outlined,
                              text: context.l10n.phoneEmpty,
                            ),
                          ],
                        )
                      : ListView.separated(
                          // Room for the button floating over the list.
                          padding: const EdgeInsets.only(top: 4, bottom: 96),
                          itemCount: folders.length,
                          separatorBuilder: (context, _) =>
                              const Divider(height: 1),
                          itemBuilder: (context, index) => _folderRow(
                            folders[index],
                            states[folders[index].id]!,
                          ),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) _reload();
  }

  Future<void> _editIgnored(LvSyncFolder folder) async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    final saved = await showIgnoredItems(context, SyncApi(client), folder);
    if (saved && mounted && !folder.paused) await _syncNow(folder);
  }

  Widget _folderRow(LvSyncFolder folder, SyncFolderState state) {
    final colorScheme = Theme.of(context).colorScheme;
    final visual = SyncStatusVisual.forFolder(
      colorScheme: colorScheme,
      paused: folder.paused,
      state: state,
      diskMissing: folder.pausedReason == 'disk-missing',
    );
    final name = folderName(folder);
    final activity = _activity;
    if (activity == null) return _row(folder, state, visual, name, null);
    return ValueListenableBuilder(
      valueListenable: activity,
      builder: (context, all, _) =>
          _row(folder, state, visual, name, all[folder.id]),
    );
  }

  Widget _row(
    LvSyncFolder folder,
    SyncFolderState state,
    SyncStatusVisual visual,
    String name,
    FolderActivity? activity,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l10n = context.l10n;
    // Waiting its turn is not syncing: a spinner on every folder read as if
    // all of them were sending something (2026-12-01).
    final queued = activity?.queued ?? false;
    final syncing = _syncingId == folder.id || (activity != null && !queued);
    final file = activity?.file;
    final status = file != null
        ? (activity!.upload
              ? l10n.activityUploading(file)
              : l10n.activityDownloading(file))
        : activity?.copying ?? false
        ? l10n.phoneCopying
        : queued
        ? l10n.activityQueued
        : syncing
        ? l10n.syncInProgress
        : [visual.label, ?lastSyncLine(state)].join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      leading: SyncFolderIcon(visual: visual),
      onTap: () => context.push('/arquivos/pasta/${folder.id}'),
      // A folder shared with me: like my own, only an icon says whose.
      title: Row(
        children: [
          Flexible(
            child: Text(
              name,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (folder.isShared) ...[
            const SizedBox(width: 6),
            Icon(
              Icons.folder_shared_outlined,
              size: 16,
              color: colorScheme.onSurfaceVariant,
              semanticLabel: context.l10n.syncSharedBy(folder.ownerName ?? ''),
            ),
          ],
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            status,
            style: textTheme.bodyMedium?.copyWith(
              color: syncing ? colorScheme.onSurfaceVariant : visual.color,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (file != null && activity!.total > 0) ...[
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: (activity.done / activity.total).clamp(0, 1),
              semanticsLabel: status,
              color: colorScheme.secondary,
              backgroundColor: colorScheme.outlineVariant,
            ),
            const SizedBox(height: 2),
            Text(
              describeProgress(activity),
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          Text(
            '${phoneFolderLabel(state.localPath)} · '
            '${folder.mode.deviceLabel}',
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          // Without a name of its own the title already is the address.
          if (folder.label.isNotEmpty)
            Text(
              l10n.phoneOnServer(normalizeServerPath(folder.path)),
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: queued
                ? const Icon(Icons.schedule)
                : syncing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            tooltip: context.l10n.syncNowTooltip(name),
            onPressed: syncing || queued || folder.paused
                ? null
                : () => _syncNow(folder),
          ),
          PopupMenuButton<String>(
            tooltip: context.l10n.syncMoreOptionsFor(name),
            onSelected: (value) {
              if (value == 'pausar') _togglePaused(folder);
              if (value == 'ignorados') _editIgnored(folder);
              if (value == 'conflitos') {
                _open(FolderConflictsScreen(folder: folder));
              }
              if (value == 'versoes') {
                _open(FolderVersionsScreen(folder: folder));
              }
              if (value == 'aqui') _confirmStopHere(folder);
              if (value == 'remover') _confirmRemove(folder);
            },
            itemBuilder: (context) => [
              // These change the folder for everyone: its owner's.
              if (!folder.isShared) ...[
                for (final (value, icon, label) in [
                  ('conflitos', Icons.call_split, context.l10n.conflictsTitle),
                  ('versoes', Icons.history, context.l10n.versionsTitle),
                  (
                    'ignorados',
                    Icons.visibility_off_outlined,
                    context.l10n.ignoredTitle,
                  ),
                ])
                  PopupMenuItem(
                    value: value,
                    child: ListTile(
                      leading: Icon(icon),
                      title: Text(label),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                const PopupMenuDivider(),
              ],
              // Pausing is the owner's (it would pause it for everyone).
              if (!folder.isShared)
                PopupMenuItem(
                  value: 'pausar',
                  child: ListTile(
                    leading: Icon(
                      folder.paused ? Icons.play_arrow : Icons.pause,
                    ),
                    title: Text(
                      folder.paused
                          ? context.l10n.syncResume
                          : context.l10n.syncPause,
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              PopupMenuItem(
                value: 'aqui',
                child: ListTile(
                  leading: const Icon(Icons.phonelink_off),
                  title: Text(context.l10n.phoneStopHere),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              // Someone else's folder is never removed from their account
              // from here — "parar neste celular" above is the whole of it.
              if (!folder.isShared)
                PopupMenuItem(
                  value: 'remover',
                  child: ListTile(
                    leading: Icon(Icons.link_off, color: colorScheme.error),
                    title: Text(
                      context.l10n.phoneRemoveFromServer,
                      style: TextStyle(color: colorScheme.error),
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NewFolderFormResult {
  _NewFolderFormResult({
    required this.label,
    required this.serverPath,
    required this.mode,
    required this.ignored,
  });

  final String label;
  final String serverPath;
  final LvSyncMode mode;
  final String ignored;
}

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog({
    required this.localPath,
    required this.files,
    required this.synced,
    this.initialLabel = '',
    this.initialServerPath = '',
    this.initialMode = LvSyncMode.bidirectional,
    this.initialIgnored = '',
  });

  final String localPath;
  final FilesApi files;
  final Set<String> synced;
  final String initialLabel;
  final String initialServerPath;
  final LvSyncMode initialMode;
  final String initialIgnored;

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  late final _labelController = TextEditingController(
    text: widget.initialLabel,
  );
  late String _serverPath = widget.initialServerPath;

  /// Null when reopened after a failure: not known any more.
  bool? _serverIsNew;
  late final _ignoredController = TextEditingController(
    text: widget.initialIgnored,
  );
  late LvSyncMode _mode = widget.initialMode;

  @override
  void dispose() {
    _labelController.dispose();
    _ignoredController.dispose();
    super.dispose();
  }

  Future<void> _pickServerFolder() async {
    final picked = await Navigator.of(context).push(
      MaterialPageRoute<ServerFolderChoice>(
        builder: (_) => ServerFolderPicker(
          files: widget.files,
          synced: widget.synced,
          suggestedName: widget.localPath
              .split('/')
              .lastWhere((s) => s.isNotEmpty, orElse: () => ''),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _serverPath = picked.path;
      _serverIsNew = picked.isNew;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant);
    return AlertDialog(
      title: Text(context.l10n.syncNewFolderTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.syncOnPhone, style: muted),
            Text(phoneFolderLabel(widget.localPath)),
            const SizedBox(height: 16),
            TextField(
              controller: _labelController,
              decoration: InputDecoration(
                labelText: context.l10n.syncNameLabel,
              ),
            ),
            const SizedBox(height: 12),
            Semantics(
              button: true,
              child: InkWell(
                onTap: _pickServerFolder,
                child: InputDecorator(
                  isEmpty: _serverPath.isEmpty,
                  decoration: InputDecoration(
                    labelText: context.l10n.syncServerFolderLabel,
                    hintText: context.l10n.syncServerFolderHint,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    helperText: switch (_serverIsNew) {
                      true => context.l10n.syncServerFolderNew,
                      false => context.l10n.syncServerFolderExists,
                      null => null,
                    },
                    helperMaxLines: 3,
                    suffixIcon: const Icon(Icons.chevron_right),
                  ),
                  child: _serverPath.isEmpty ? null : Text(_serverPath),
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<LvSyncMode>(
              initialValue: _mode,
              decoration: InputDecoration(
                labelText: context.l10n.syncModeLabel,
              ),
              // Without isExpanded the item keeps its natural width, and on a
              // narrow phone the longest mode ("Enviar e receber") did not fit
              // the row: the dialog painted Flutter's overflow stripe across
              // itself. The ellipsis is the same guard for a translation
              // longer still.
              isExpanded: true,
              items: [
                for (final mode in const [
                  LvSyncMode.bidirectional,
                  LvSyncMode.receiveOnly,
                  LvSyncMode.sendOnly,
                ])
                  DropdownMenuItem(
                    value: mode,
                    child: Text(
                      mode.deviceLabel,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _mode = value!),
            ),
            const SizedBox(height: 6),
            Text(_mode.deviceHelp(context.l10n.syncDeviceWord), style: muted),
            ExpansionTile(
              title: Text(context.l10n.ignoredAdvanced),
              tilePadding: EdgeInsets.zero,
              // Room for the field's label, which the tile clips otherwise.
              childrenPadding: const EdgeInsets.only(top: 8),
              shape: const Border(),
              initiallyExpanded: widget.initialIgnored.isNotEmpty,
              children: [
                IgnoredItemsField(
                  controller: _ignoredController,
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          onPressed:
              _serverPath.isEmpty ||
                  unreadableIgnoredLine(_ignoredController.text) != null
              ? null
              : () => Navigator.of(context).pop(
                  _NewFolderFormResult(
                    label: _labelController.text.trim(),
                    serverPath: _serverPath,
                    mode: _mode,
                    ignored: _ignoredController.text,
                  ),
                ),
          child: Text(context.l10n.syncCreate),
        ),
      ],
    );
  }
}
