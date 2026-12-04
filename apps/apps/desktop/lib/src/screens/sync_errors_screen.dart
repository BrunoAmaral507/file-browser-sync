import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../desktop/open_path.dart';
import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../widgets/content_panel.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/screen_shortcuts.dart';

/// Lists the specific files Syncthing currently reports as failed to sync
/// within [folder] — a folder's overall status can show "Erro" with no
/// further detail; this is the ownCloud-style breakdown of which files and
/// why (GET /api/sync/folders/{id}/errors). Diagnostic only, no resolve
/// action — unlike SyncConflictsScreen, there's nothing here for the user to
/// choose between.
class SyncErrorsScreen extends ConsumerStatefulWidget {
  const SyncErrorsScreen({super.key, required this.folder});

  final LvSyncFolder folder;

  @override
  ConsumerState<SyncErrorsScreen> createState() => _SyncErrorsScreenState();
}

/// One failing file and where it failed — this computer's engine or the
/// server's.
typedef _FileFailure = ({String path, String error, bool here});

class _SyncErrorsScreenState extends ConsumerState<SyncErrorsScreen> {
  Future<List<_FileFailure>>? _future;

  /// This folder on this computer (local engine config); null while the
  /// engine is not running — then there is nothing to open.
  String? _localRoot;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  SyncApi? get _syncApi {
    final client = ref.read(sessionProvider).client;
    return client == null ? null : SyncApi(client);
  }

  void _reload() {
    // Block body, not `() => _future = ...`: an assignment expression
    // evaluates to the assigned value (the real Future here), and an
    // arrow-body closure returns that value when called regardless of its
    // static VoidCallback typing — Flutter's setState() inspects the actual
    // runtime return value and throws "callback argument returned a
    // Future" the moment it sees one.
    setState(() {
      _future = _load();
    });
  }

  /// Both sides: the server's list (GET …/errors) and this computer's own
  /// engine — a file this PC cannot write is only known here.
  Future<List<_FileFailure>> _load() async {
    final api = _syncApi;
    final server = api == null
        ? const <LvFileError>[]
        : await api.folderErrors(widget.folder.id);
    var local = const <({String path, String error})>[];
    String? localFolderError;
    final engine = ref.read(sessionProvider).syncCoordinator?.engine;
    try {
      if (engine != null) {
        _localRoot = (await engine.folderPaths())[widget.folder.stFolderId];
        local = await engine.localFolderErrors(widget.folder.stFolderId);
        final status = await engine.localFolderStatus(widget.folder.stFolderId);
        if (status.state == 'error' && status.error.isNotEmpty) {
          localFolderError = status.error;
        }
      }
    } catch (_) {
      // Local engine not running: the server's list alone.
    }
    return [
      // The whole folder stopped here (path '' = the folder itself).
      if (localFolderError != null)
        (path: '', error: localFolderError, here: true),
      for (final e in local) (path: e.path, error: e.error, here: true),
      for (final e in server) (path: e.path, error: e.error, here: false),
    ];
  }

  /// Opens the file manager on the failing file (selected), or on the folder
  /// itself for a whole-folder failure. A server-side failure points at
  /// this computer's copy, the one that can be looked at here.
  Future<void> _reveal(_FileFailure failure) async {
    final root = _localRoot;
    if (root == null) return;
    bool ok;
    if (failure.path.isEmpty) {
      ok = await openPath(root);
    } else {
      ok = await revealPath('$root/${failure.path}');
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.historyCannotOpenFileManager)),
      );
    }
  }

  Future<void> _showContextMenu(
    BuildContext context,
    Offset position,
    _FileFailure failure,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: true,
          child: ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(
              failure.path.isEmpty
                  ? context.l10n.historyOpenFolder
                  : context.l10n.historyShowInFolder,
            ),
          ),
        ),
      ],
    );
    if (choice == true) await _reveal(failure);
  }

  @override
  Widget build(BuildContext context) {
    return ScreenShortcuts(
      onRefresh: _reload,
      child: Scaffold(
        appBar: FbSyncAppBar(
          title: context.l10n.syncErrorsTitle,
          subtitle: widget.folder.label.isEmpty
              ? widget.folder.path
              : widget.folder.label,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: context.l10n.historyRefreshTooltip,
              onPressed: _reload,
            ),
          ],
        ),
        body: ContentPanel(
          child: FutureBuilder<List<_FileFailure>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return PanelMessage(
                  icon: Icons.error_outline,
                  message: context.l10n.syncErrorsLoadFailed(
                    friendlyErrorMessage(snapshot.error!),
                  ),
                  details: '${snapshot.error}',
                  action: OutlinedButton(
                    onPressed: _reload,
                    child: Text(context.l10n.commonTryAgain),
                  ),
                );
              }
              final errors = snapshot.data ?? const [];
              if (errors.isEmpty) {
                return PanelMessage(
                  icon: Icons.check_circle_outline,
                  message: context.l10n.syncErrorsEmpty,
                );
              }
              final colorScheme = Theme.of(context).colorScheme;
              return ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: errors.length,
                separatorBuilder: (context, _) =>
                    Divider(height: 1, color: colorScheme.outlineVariant),
                itemBuilder: (context, index) {
                  final error = errors[index];
                  final reason = friendlySyncError(error.error);
                  final canReveal = _localRoot != null;
                  return GestureDetector(
                    onSecondaryTapUp: canReveal
                        ? (d) =>
                              _showContextMenu(context, d.globalPosition, error)
                        : null,
                    child: ListTile(
                      leading: Icon(
                        Icons.error_outline,
                        color: colorScheme.error,
                      ),
                      title: Text(
                        error.path.isEmpty
                            ? context.l10n.syncErrorsWholeFolder
                            : displayItemPath(error.path),
                      ),
                      subtitle: Text(
                        error.here
                            ? context.l10n.syncErrorsOnThisComputer(reason)
                            : context.l10n.syncErrorsOnServer(reason),
                      ),
                      // The raw Syncthing text stays one hover away, for
                      // whoever needs to look it up.
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (reason != error.error)
                            Tooltip(
                              message: error.error,
                              child: Icon(
                                Icons.info_outline,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          if (canReveal)
                            IconButton(
                              icon: const Icon(Icons.folder_open_outlined),
                              tooltip: error.path.isEmpty
                                  ? context.l10n.historyOpenFolder
                                  : context.l10n.historyShowInFolder,
                              onPressed: () => _reveal(error),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
