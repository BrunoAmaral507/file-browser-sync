import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/message_panel.dart';
import 'folders_shared.dart';

typedef _Versions = ({
  Map<String, List<LvFileVersion>> versions,
  Set<String>? existing,
});

/// The old versions of one folder's files, with Restaurar — the desktop's
/// SyncVersionsScreen, on a phone. What was deleted is here too (the Lixeira
/// shows only those).
class FolderVersionsScreen extends ConsumerStatefulWidget {
  const FolderVersionsScreen({super.key, required this.folder});

  final LvSyncFolder folder;

  @override
  ConsumerState<FolderVersionsScreen> createState() =>
      _FolderVersionsScreenState();
}

class _FolderVersionsScreenState extends ConsumerState<FolderVersionsScreen> {
  late Future<_Versions> _future = _load();
  String _query = '';
  bool _busy = false;

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<_Versions> _load() async {
    final client = ref.read(sessionProvider).client;
    if (client == null) throw StateError('no session');
    final api = SyncApi(client);
    final versions = await api.listVersions(widget.folder.id);
    // Which files still exist, to mark the deleted ones; without the tree
    // nothing is marked rather than guessed.
    Set<String>? existing;
    try {
      final found = <String>{};
      void walk(LvSyncTreeNode n) {
        if (!n.isDir) found.add(n.path.replaceFirst(RegExp(r'^/+'), ''));
        n.entries.forEach(walk);
      }

      walk(await api.folderTree(widget.folder.id));
      existing = found;
    } catch (_) {}
    return (versions: versions, existing: existing);
  }

  Future<void> _restore(String path, LvFileVersion version) async {
    final l10n = context.l10n;
    final name = path.split('/').last;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.versionsRestoreTitle),
        content: Text(
          l10n.versionsRestoreMessage(
            name,
            formatDateTimePtBr(version.versionTime),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.trashRestore),
          ),
        ],
      ),
    );
    final session = ref.read(sessionProvider);
    final client = session.client;
    if (ok != true || !mounted || client == null) return;
    setState(() => _busy = true);
    String said;
    try {
      await SyncApi(client).restoreVersion(
        widget.folder.id,
        path: path,
        versionTime: version.versionTime,
      );
      said = l10n.versionsRestored(name);
      // This phone's copy follows now instead of on the next pass.
      syncSoon(session.syncCoordinator, widget.folder);
    } catch (e) {
      said = friendlyErrorMessage(e);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(said)));
    _reload();
  }

  Widget _tile(LvVersionedFile file) {
    final l10n = context.l10n;
    final path = file.path;
    final slash = path.lastIndexOf('/');
    return ExpansionTile(
      key: PageStorageKey(path),
      // Material's default draws full-contrast lines around an open tile.
      shape: Border.symmetric(
        horizontal: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
      leading: Icon(file.deleted ? Icons.delete_outline : Icons.history),
      title: Text(path.split('/').last),
      subtitle: Text(
        [
          if (slash > 0) path.substring(0, slash),
          if (file.deleted) l10n.versionsDeleted,
          l10n.versionsCount(file.versions.length),
        ].join(' · '),
      ),
      children: [
        for (final v in file.versions)
          ListTile(
            title: Text(formatDateTimePtBr(v.versionTime, seconds: true)),
            subtitle: Text(formatFileSize(v.size)),
            trailing: OutlinedButton(
              onPressed: _busy ? null : () => _restore(path, v),
              child: Text(l10n.trashRestore),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: FbSyncAppBar(
        title: l10n.versionsTitle,
        subtitle: folderName(widget.folder),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRefresh,
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<_Versions>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return MessagePanel(
              icon: Icons.cloud_off,
              message: friendlyErrorMessage(snapshot.error!),
              action: OutlinedButton(
                onPressed: _reload,
                child: Text(l10n.commonRetry),
              ),
            );
          }
          final data = snapshot.data!;
          if (data.versions.isEmpty) {
            return MessagePanel(
              icon: Icons.history_toggle_off,
              message: l10n.versionsEmpty,
            );
          }
          final files = organizeVersions(
            data.versions,
            existing: data.existing,
            query: _query,
          );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: l10n.versionsSearch,
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(
                child: files.isEmpty
                    ? MessagePanel(
                        icon: Icons.search_off,
                        message: l10n.versionsNoMatch,
                      )
                    : ListView.builder(
                        itemCount: files.length,
                        itemBuilder: (_, i) => _tile(files[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
