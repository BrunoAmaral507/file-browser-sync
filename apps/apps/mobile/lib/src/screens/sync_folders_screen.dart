import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../sync/link_decision.dart';
import '../sync/marker_scan.dart';
import '../sync/storage_access.dart';
import '../sync/sync_state_store.dart';
import '../widgets/app_drawer.dart';
import '../widgets/fbsync_app_bar.dart';
import 'folders_shared.dart';

/// The folders of the account that this phone does NOT sync — synced on the
/// computer, or made on the web. Each one offers the single action that was
/// missing: take it here too. Once taken, it moves to FilesScreen, which is
/// where pausing and stopping live.
///
/// It never names the other device. The server keeps folders and paired
/// devices as two unrelated lists (server/sync/models.go), and the
/// Syncthing config only records which devices *may* have a folder, so
/// "no seu PC" would be a guess — notOnThisDevice() says only what is true.
class SyncFoldersScreen extends ConsumerStatefulWidget {
  const SyncFoldersScreen({super.key});

  @override
  ConsumerState<SyncFoldersScreen> createState() => _SyncFoldersScreenState();
}

class _SyncFoldersScreenState extends ConsumerState<SyncFoldersScreen> {
  Future<FoldersAndStates>? _future;

  /// The folder being taken onto this phone, if any.
  String? _adopting;

  /// folderId → phone folder found by the marker scan. A reinstall wipes
  /// the app's own record of which folder went where, so without this the
  /// person's own folder is presented as somebody else's and they have to
  /// hunt for it in the picker. Empty until the scan runs, and empty
  /// forever on a phone that has nothing marked.
  Map<String, String> _found = const {};

  /// The account's folders as last loaded — only so a warning can name
  /// another folder instead of showing its id.
  List<LvSyncFolder> _lastFolders = const [];
  bool _scanning = false;
  bool _scanned = false;

  /// Looks for folders that already synced here, once per session and only
  /// when there is something to find: at least one folder of the account
  /// with no local state. Needs "Acesso a todos os arquivos" — without it
  /// a scan silently sees almost nothing, so it is not even attempted.
  Future<void> _scanForMarked(List<LvSyncFolder> missing) async {
    if (_scanned || _scanning || missing.isEmpty) return;
    if (!await StorageAccess.hasAllFilesAccess()) return;
    final root = await externalStorageRoot();
    if (root == null || !mounted) return;

    setState(() => _scanning = true);
    try {
      final found = await findMarkedFolders(root);
      if (!mounted) return;
      setState(() {
        _found = found;
        _scanned = true;
      });
    } catch (_) {
      // A scan is a convenience: failing it just means picking by hand.
      if (mounted) setState(() => _scanned = true);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<FoldersAndStates> _loadFoldersAndStates(LvApiClient client) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    final folders = await SyncApi(client).listFolders(includeShared: true);
    final states = await coordinator?.loadStates() ?? {};
    _lastFolders = folders;
    return (folders, states);
  }

  void _reload() {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    setState(() {
      _future = _loadFoldersAndStates(client);
    });
  }

  Future<void> _refresh() async {
    _reload();
    try {
      await _future;
    } catch (_) {
      // The list shows the error.
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Brings [folder] onto this phone. Nothing is created on the server: the
  /// folder is already offered to every device of its owner (PairDevice and
  /// CreateFolder share it with all of them), so this only records which
  /// phone folder it matches and runs the first pass.
  Future<void> _syncHere(LvSyncFolder folder, {String? knownPath}) async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null || _adopting != null) return;
    final name = folderName(folder);

    // What is about to happen, before Android's folder picker takes over
    // the screen: this pairs an existing server folder with a phone
    // folder. Skipped when the scan already found which folder it is —
    // there is nothing to pick and nothing to explain.
    if (knownPath == null) {
      // How big the thing is, before the picker: adopting brings the whole
      // folder down, and the phone is where that hurts. Best-effort and
      // started here so the dialog can show it as it arrives (the endpoint
      // gives up at 8 s with partial: true).
      final client = ref.read(sessionProvider).client;
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.sync),
          title: Text(syncHereAction(context.l10n.syncDeviceWord)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.syncHerePickFolder(name)),
              if (client != null) ...[
                const SizedBox(height: 12),
                _ServerSizeLine(client: client, path: folder.path),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.l10n.commonContinue),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return;
    }

    await StorageAccess.ensure(context);
    if (!mounted) return;

    // Now, not only when the screen loaded. Uninstalling revokes "Acesso a
    // todos os arquivos", so on the first run after a reinstall — exactly
    // what the scan is for — it could not run, and it does not prompt on
    // its own. The permission was just asked for, so look again: this
    // folder may name itself on disk, and then there is nothing to pick.
    var foundPath = knownPath;
    if (foundPath == null) {
      await _scanForMarked([folder]);
      if (!mounted) return;
      foundPath = _found[folder.id];
    }

    final localDir =
        foundPath ??
        await FilePicker.getDirectoryPath(
          dialogTitle: context.l10n.syncPickFolderTitle,
        );
    if (localDir == null || !mounted) return;

    // Is this folder already spoken for, and does it remember syncing with
    // this very folder of the account? decideLink is pure so each branch
    // is unit-tested without driving the picker (link_decision_test.dart).
    final states = await coordinator.loadStates();
    final decision = decideLink(
      folderId: folder.id,
      localPath: localDir,
      marker: coordinator.inspectLocalFolder(localDir),
      states: states,
      serverUrl: ref.read(sessionProvider).client?.baseUrl,
    );
    if (!mounted) return;
    if (!await _confirmDecision(decision, states)) return;
    if (!mounted) return;

    // Captured before the awaits below: reading it off the context after
    // one is exactly what use_build_context_synchronously warns about.
    final l10n = context.l10n;
    setState(() => _adopting = folder.id);
    try {
      String done;
      if (decision is LinkResume) {
        // Pick up where this phone left off instead of treating every
        // file as new — see PollingSyncEngine.resumeBaseline.
        final resumed = await coordinator.resumeLocalFolder(
          folder,
          localDir,
          decision.lastSyncAt,
        );
        done = l10n.syncResumeDone(name, resumed.resumed);
        if (resumed.needsCheck > 0) {
          done = '$done ${l10n.syncResumeChecked(resumed.needsCheck)}';
        }
      } else {
        await coordinator.linkLocalFolder(folder.id, localDir);
        done = l10n.syncHereDone(name);
      }
      await coordinator.syncFolder(folder);
      if (!mounted) return;
      _snack(done);
      // It belongs to Arquivos now.
      context.go('/arquivos');
    } catch (e) {
      if (!mounted) return;
      // The link stays on purpose: the folder shows up in Arquivos and a
      // "Sincronizar agora" there retries, instead of throwing away the
      // phone folder that was just chosen.
      _snack(l10n.syncHereFailed(name, friendlyErrorMessage(e)));
      _reload();
    } finally {
      if (mounted) setState(() => _adopting = null);
    }
  }

  /// Asks before linking a folder that is already spoken for. Returns
  /// whether to go ahead; the quiet decisions (resume, fresh) never ask.
  Future<bool> _confirmDecision(
    LinkDecision decision,
    Map<String, SyncFolderState> states,
  ) async {
    if (decision is LinkNested) {
      await showNestedRefusal(context, decision);
      return false;
    }
    final (String title, String message) = switch (decision) {
      LinkInUseHere(:final otherFolderId) => (
        context.l10n.syncFolderInUseTitle,
        context.l10n.syncFolderInUseMessage(_nameOf(otherFolderId)),
      ),
      LinkMarkedForOther(:final otherFolderId) => (
        context.l10n.syncMarkedForOtherTitle,
        context.l10n.syncMarkedForOtherMessage(_nameOf(otherFolderId)),
      ),
      LinkOtherServer(:final server) => (
        context.l10n.syncOtherServerTitle,
        context.l10n.syncOtherServerMessage(server),
      ),
      LinkResume() || LinkFresh() || LinkNested() => ('', ''),
    };
    if (title.isEmpty) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: Text(title),
        content: Text(message),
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
    return go == true;
  }

  /// The name of another folder of the account, for a warning. It may not
  /// be in the list at all (deleted, or another account's), and a warning
  /// is no place to show a raw id.
  String _nameOf(String folderId) {
    final all = _lastFolders;
    for (final f in all) {
      if (f.id == folderId) return folderName(f);
    }
    return context.l10n.syncFolderOtherName;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/arquivos');
      },
      child: Scaffold(
        drawer: const AppDrawer(current: '/sincronizacao'),
        appBar: FbSyncAppBar(
          leading: const OpenDrawerButton(),
          title: context.l10n.syncTitle,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: context.l10n.commonRefresh,
              onPressed: _reload,
            ),
          ],
        ),
        body: FutureBuilder<FoldersAndStates>(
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
            // The complement of Arquivos. Folders shared with me are in
            // here too: before, one with no copy on this phone was hidden
            // altogether, and there was no way to ever sync it.
            final folders = [
              for (final f in all)
                if (!states.containsKey(f.id)) f,
            ];
            // Something to look for: find the ones that already synced
            // here before the person has to hunt for them in the picker.
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _scanForMarked(folders),
            );
            return RefreshIndicator(
              onRefresh: _refresh,
              child: folders.isEmpty
                  ? ListView(
                      children: [
                        const SizedBox(height: 80),
                        EmptyMessage(
                          icon: Icons.devices,
                          text: otherDevicesEmpty(context.l10n.syncDeviceWord),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(top: 4, bottom: 24),
                      itemCount: folders.length,
                      separatorBuilder: (context, _) =>
                          const Divider(height: 1),
                      itemBuilder: (context, index) =>
                          _folderRow(folders[index]),
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _folderRow(LvSyncFolder folder) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final name = folderName(folder);
    final adopting = _adopting == folder.id;
    final foundAt = _found[folder.id];
    // Not a ListTile with the button in `trailing`: there the button takes
    // its natural width — "Sincronizar neste celular" is most of a phone —
    // and squeezed the name and path to about one word per line.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                foundAt != null ? Icons.restore : Icons.phonelink_off,
                size: 36,
                color: foundAt != null
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (folder.isShared) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.folder_shared_outlined,
                            size: 16,
                            color: colorScheme.onSurfaceVariant,
                            semanticLabel: context.l10n.syncSharedBy(
                              folder.ownerName ?? '',
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      foundAt != null
                          ? context.l10n.syncFoundHere(foundAt)
                          : notOnThisDevice(context.l10n.syncDeviceWord),
                      style: textTheme.bodyMedium?.copyWith(
                        color: foundAt != null
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      '${folder.path} · ${folder.mode.deviceLabel}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: adopting
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : FilledButton.tonal(
                    onPressed: _adopting != null
                        ? null
                        : () => _syncHere(folder, knownPath: foundAt),
                    child: Text(
                      foundAt != null
                          ? context.l10n.syncResumeHere
                          : syncHereAction(context.l10n.syncDeviceWord),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// How much a folder of the account holds on the server, shown while someone
/// decides whether to sync it onto this phone â adopting brings all of it
/// down. It owns the request so no result goes unwatched, and anything that
/// goes wrong (offline, a server too busy to walk the tree) shows nothing:
/// this is context, never a reason to stop someone from adopting.
class _ServerSizeLine extends StatefulWidget {
  const _ServerSizeLine({required this.client, required this.path});

  final LvApiClient client;
  final String path;

  @override
  State<_ServerSizeLine> createState() => _ServerSizeLineState();
}

class _ServerSizeLineState extends State<_ServerSizeLine> {
  ({int bytes, int files, bool partial})? _size;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    ({int bytes, int files, bool partial})? size;
    try {
      size = await FilesApi(widget.client).size(widget.path);
    } catch (_) {
      // Best-effort: the line simply does not appear.
    }
    if (!mounted) return;
    setState(() {
      _size = size;
      _done = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    if (!_done) return Text(context.l10n.syncHereMeasuring, style: style);
    final size = _size;
    if (size == null) return const SizedBox.shrink();
    final formatted = formatFileSize(size.bytes);
    return Text(
      size.partial
          ? context.l10n.syncHereServerSizePartial(formatted, size.files)
          : context.l10n.syncHereServerSize(formatted, size.files),
      style: style,
    );
  }
}
