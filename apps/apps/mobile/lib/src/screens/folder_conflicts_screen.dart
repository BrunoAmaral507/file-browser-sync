import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/message_panel.dart';
import 'folders_shared.dart';

typedef _Conflict = ({
  LvConflictCopy copy,
  FileEntry? current,
  FileEntry? other,
});

/// The files of one folder changed in two places at once, and which side
/// stays — the desktop's SyncConflictsScreen, on a phone.
class FolderConflictsScreen extends ConsumerStatefulWidget {
  const FolderConflictsScreen({super.key, required this.folder});

  final LvSyncFolder folder;

  @override
  ConsumerState<FolderConflictsScreen> createState() =>
      _FolderConflictsScreenState();
}

class _FolderConflictsScreenState extends ConsumerState<FolderConflictsScreen> {
  late Future<List<_Conflict>> _future = _load();
  bool _busy = false;

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<List<_Conflict>> _load() async {
    final client = ref.read(sessionProvider).client;
    if (client == null) throw StateError('no session');
    final files = FilesApi(client);
    final root = widget.folder.path.replaceAll(RegExp(r'^/+|/+$'), '');
    Future<FileEntry?> stat(String rel) async {
      try {
        return await files.get('/$root/$rel');
      } catch (_) {
        return null;
      }
    }

    final paths = await SyncApi(client).listConflicts(widget.folder.id);
    return [
      for (final copy in paths.map(parseConflictPath))
        (
          copy: copy,
          current: await stat(copy.originalPath),
          other: await stat(copy.copyPath),
        ),
    ];
  }

  Future<void> _resolve(LvConflictCopy c, {required bool keepCopy}) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          keepCopy
              ? l10n.conflictsKeepCopyTitle
              : l10n.conflictsKeepCurrentTitle,
        ),
        content: Text(
          // The side that loses becomes an old version: nothing is lost.
          keepCopy
              ? l10n.conflictsKeepCopyMessage(c.name)
              : l10n.conflictsKeepCurrentMessage(c.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              keepCopy ? l10n.conflictsKeepCopy : l10n.conflictsKeepCurrent,
            ),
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
      await SyncApi(client).resolveConflict(
        widget.folder.id,
        path: c.copyPath,
        action: keepCopy ? LvConflictAction.keep : LvConflictAction.discard,
      );
      said = l10n.conflictsResolved(c.name);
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

  Widget _side(String title, FileEntry? file, String missing) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.bodyMedium),
          Text(
            file == null
                ? missing
                : context.l10n.conflictsSide(
                    formatDateTimePtBr(file.modified),
                    formatFileSize(file.size),
                  ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(_Conflict c) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final slash = c.copy.originalPath.lastIndexOf('/');
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.copy.name, style: theme.textTheme.titleMedium),
          if (slash > 0)
            Text(
              c.copy.originalPath.substring(0, slash),
              style: theme.textTheme.bodySmall,
            ),
          _side(l10n.conflictsCurrent, c.current, l10n.conflictsMissing),
          _side(l10n.conflictsCopy, c.other, l10n.conflictsUnreadable),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: _busy || c.current == null
                    ? null
                    : () => _resolve(c.copy, keepCopy: false),
                child: Text(l10n.conflictsKeepCurrent),
              ),
              OutlinedButton(
                onPressed: _busy || c.other == null
                    ? null
                    : () => _resolve(c.copy, keepCopy: true),
                child: Text(l10n.conflictsKeepCopy),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: FbSyncAppBar(
        title: l10n.conflictsTitle,
        subtitle: folderName(widget.folder),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: l10n.commonRefresh,
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<List<_Conflict>>(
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
          final conflicts = snapshot.data!;
          if (conflicts.isEmpty) {
            return MessagePanel(
              icon: Icons.check_circle_outline,
              message: l10n.conflictsEmpty,
            );
          }
          return ListView.separated(
            itemCount: conflicts.length + 1,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) => i == 0
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(l10n.conflictsIntro),
                  )
                : _tile(conflicts[i - 1]),
          );
        },
      ),
    );
  }
}
