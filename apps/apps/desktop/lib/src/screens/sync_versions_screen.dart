import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../widgets/content_panel.dart';
import '../widgets/dialog_title.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/screen_shortcuts.dart';

/// Lists retained old versions of files within [folder] (Syncthing's
/// "simple" versioner, see server/sync/stclient.go defaultVersioning)
/// and lets the user restore one.
class SyncVersionsScreen extends ConsumerStatefulWidget {
  const SyncVersionsScreen({
    super.key,
    required this.folder,
    this.initialQuery = '',
  });

  /// Pre-filled search — a file's path when opened from its tree menu.
  final String initialQuery;

  final LvSyncFolder folder;

  @override
  ConsumerState<SyncVersionsScreen> createState() => _SyncVersionsScreenState();
}

typedef _VersionsData = ({
  Map<String, List<LvFileVersion>> versions,
  Set<String>? existing,
  LvVersionUsage? usage,
});

class _SyncVersionsScreenState extends ConsumerState<SyncVersionsScreen> {
  Future<_VersionsData>? _future;
  late String _query = widget.initialQuery;
  late final TextEditingController _search = TextEditingController(
    text: widget.initialQuery,
  );

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  SyncApi? get _syncApi {
    final client = ref.read(sessionProvider).client;
    return client == null ? null : SyncApi(client);
  }

  void _reload() {
    // Block body, not `() => _future = ...` — see sync_errors_screen.dart's
    // _reload for why the arrow form crashes setState() at runtime.
    setState(() {
      _future = _load();
    });
  }

  /// The versions, plus which files exist in the folder now (from its
  /// tree) so deleted ones can be marked; without the tree nothing is
  /// marked rather than guessed.
  Future<_VersionsData> _load() async {
    final api = _syncApi;
    // Same reason as TrashScreen._load: an empty result is a claim about
    // the server that a session which is not ready cannot make.
    if (api == null) throw StateError('no session client yet');
    final versions = await api.listVersions(widget.folder.id);
    Set<String>? existing;
    try {
      final tree = await api.folderTree(widget.folder.id);
      existing = {};
      void walk(LvSyncTreeNode n) {
        if (!n.isDir) {
          existing!.add(n.path.replaceFirst(RegExp(r'^/+'), ''));
        }
        n.entries.forEach(walk);
      }

      walk(tree);
    } catch (_) {
      existing = null;
    }
    // How long versions are kept — set by an admin; context, so a failure
    // just leaves the line out.
    LvVersionUsage? usage;
    try {
      usage = await api.retention();
    } catch (_) {}
    return (versions: versions, existing: existing, usage: usage);
  }

  Future<void> _confirmRestore(String path, LvFileVersion version) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.restore,
          text: context.l10n.versionsRestoreTitle,
          // Nothing is lost (the current content becomes an old version):
          // a neutral tone, not the warning one.
          color: Theme.of(context).colorScheme.primary,
        ),
        content: Text(
          // Same promise as the web's sync.confirmRestore: Syncthing's
          // restore archives the current content before replacing it.
          context.l10n.versionsRestoreMessage(
            path,
            formatDateTimePtBr(version.versionTime),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.historyRestore),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _restore(path, version);
  }

  Future<void> _restore(String path, LvFileVersion version) async {
    try {
      await _syncApi?.restoreVersion(
        widget.folder.id,
        path: path,
        versionTime: version.versionTime,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.historyRestored(path))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenShortcuts(
      onRefresh: _reload,
      child: Scaffold(
        appBar: FbSyncAppBar(
          title: context.l10n.versionsTitle,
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
          child: FutureBuilder<_VersionsData>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return PanelMessage(
                  icon: Icons.error_outline,
                  message: context.l10n.versionsLoadFailed(
                    friendlyErrorMessage(snapshot.error!),
                  ),
                  details: '${snapshot.error}',
                  action: OutlinedButton(
                    onPressed: _reload,
                    child: Text(context.l10n.commonTryAgain),
                  ),
                );
              }
              final data = snapshot.data;
              final versions = data?.versions ?? const {};
              if (versions.isEmpty) {
                // Opened for one file: answer about that file, not the
                // whole folder.
                return PanelMessage(
                  icon: Icons.history_toggle_off,
                  message: widget.initialQuery.isEmpty
                      ? context.l10n.versionsEmptyFolder
                      : context.l10n.versionsEmptyFile,
                );
              }
              final files = organizeVersions(
                versions,
                existing: data?.existing,
                query: _query,
              );
              final colorScheme = Theme.of(context).colorScheme;
              return Column(
                // Stretched: the rule line reads left-aligned like the rest.
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: context.l10n.versionsSearchHint,
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  if (data?.usage case final usage?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text(
                        context.l10n.versionsRule(
                          retentionRuleText(
                            usage.policy,
                            hasQuota: usage.hasQuota,
                          ),
                          versionUsageText(usage),
                        ),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  Expanded(
                    child: files.isEmpty
                        ? PanelMessage(
                            icon: Icons.search_off,
                            message:
                                _query == widget.initialQuery &&
                                    _query.isNotEmpty
                                ? context.l10n.versionsEmptyFile
                                : context.l10n.versionsNoMatch,
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            itemCount: files.length,
                            itemBuilder: (context, index) {
                              final file = files[index];
                              final path = file.path;
                              final fileVersions = file.versions;
                              return ExpansionTile(
                                // Material's default draws full-contrast lines above and
                                // below an open tile; the panel's own dividers are subtler.
                                shape: Border.symmetric(
                                  horizontal: BorderSide(
                                    color: colorScheme.outlineVariant,
                                  ),
                                ),
                                collapsedShape: const Border(),
                                // Neutral: a deleted file is the thing being
                                // looked for here, not a danger — red is kept
                                // for errors. The words say "apagado".
                                leading: Icon(
                                  file.deleted
                                      ? Icons.delete_outline
                                      : Icons.history,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                // The name first; where it lives, second.
                                title: Text(path.split('/').last),
                                // When, and whether the file still exists — what someone
                                // hunting for a deleted or overwritten file needs first.
                                subtitle: Text(
                                  [
                                    if (path.contains('/'))
                                      path.substring(0, path.lastIndexOf('/')),
                                    if (file.deleted)
                                      context.l10n.versionsDeletedFromFolder,
                                    context.l10n.historyVersionCount(
                                      fileVersions.length,
                                    ),
                                    context.l10n.versionsLatest(
                                      relativeTimePtBr(file.latest),
                                    ),
                                  ].join(' · '),
                                ),
                                children: fileVersions
                                    .map(
                                      (v) => ListTile(
                                        title: Text(
                                          formatDateTimePtBr(
                                            v.versionTime,
                                            seconds: true,
                                          ),
                                        ),
                                        subtitle: Text(formatFileSize(v.size)),
                                        // Same button as the Lixeira's
                                        // Restaurar: the same action.
                                        trailing: FilledButton.tonal(
                                          onPressed: () =>
                                              _confirmRestore(path, v),
                                          child: Text(
                                            context.l10n.historyRestore,
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
