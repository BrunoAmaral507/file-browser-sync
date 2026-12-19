import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../widgets/app_shell.dart';
import '../widgets/content_panel.dart';
import '../widgets/dialog_title.dart';

/// The Lixeira: files the user deleted — in synced folders (on any device)
/// or on the web outside them ("Meus arquivos") — still kept among the old
/// versions, with Restaurar and Excluir definitivamente. Same list as the web's
/// SyncTrash.vue (GET /api/sync/trash); the admin's retention limits decide
/// how long things stay.
class TrashScreen extends ConsumerStatefulWidget {
  const TrashScreen({super.key});

  @override
  ConsumerState<TrashScreen> createState() => _TrashScreenState();
}

typedef _TrashData = ({List<LvTrashItem> items, LvVersionUsage? usage});

class _TrashScreenState extends ConsumerState<TrashScreen> {
  Future<_TrashData>? _future;
  bool _busy = false;

  /// Files being emptied, while the server works: the list gives way to a
  /// message — 70 thousand greyed rows read as "nothing happened".
  int? _emptying;
  StreamSubscription<LvSyncEvent>? _events;
  Timer? _reloadDebounce;

  SyncApi? get _api {
    final client = ref.read(sessionProvider).client;
    return client == null ? null : SyncApi(client);
  }

  @override
  void initState() {
    super.initState();
    _reload();
    // A folder settling on the server may have just put something in the
    // Lixeira (a delete on this computer): show it without a manual F5.
    _events = ref.read(sessionProvider).syncCoordinator?.watchEvents().listen((
      e,
    ) {
      if (e.type != 'StateChanged' || e.data['to'] != 'idle') return;
      _reloadDebounce?.cancel();
      _reloadDebounce = Timer(const Duration(seconds: 2), () {
        if (mounted && !_busy) _reload();
      });
    });
  }

  @override
  void dispose() {
    _events?.cancel();
    _reloadDebounce?.cancel();
    super.dispose();
  }

  void _reload() {
    // Block body: an arrow returning the assigned Future makes setState()
    // throw (see sync_errors_screen.dart's _reload).
    setState(() {
      _future = _load();
    });
  }

  Future<_TrashData> _load() async {
    final api = _api;
    // Never an empty list here: "Lixeira vazia" is a statement about the
    // server, and a session that is not ready yet cannot make it. Throwing
    // lands on the error state, which says so and offers "Tentar de novo".
    if (api == null) throw StateError('no session client yet');
    final items = await api.listTrash();
    LvVersionUsage? usage;
    try {
      usage = await api.retention();
    } catch (_) {
      // The rule is context; the list is what matters.
    }
    return (items: items, usage: usage);
  }

  static String _name(String path) => path.split('/').last;

  static String _where(LvTrashItem item) {
    final dir = item.path.contains('/')
        ? item.path.substring(0, item.path.lastIndexOf('/'))
        : '';
    return dir.isEmpty ? item.folderLabel : '${item.folderLabel} / $dir';
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.delete_forever_outlined,
          text: title,
          color: Theme.of(context).colorScheme.error,
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _restore(LvTrashItem item) => _run(
    () async => _api?.restoreVersion(
      item.folderId,
      path: item.path,
      versionTime: item.latestTaken,
    ),
    context.l10n.historyRestored(_name(item.path)),
  );

  Future<void> _purge(LvTrashItem item) async {
    final ok = await _confirm(
      title: context.l10n.trashPurgeTitle,
      message: context.l10n.trashPurgeMessage(_name(item.path)),
      action: context.l10n.trashPurge,
    );
    if (!ok || !mounted) return;
    await _run(
      () async => _api?.purgeVersions(item.folderId, path: item.path),
      context.l10n.trashPurged(_name(item.path)),
    );
  }

  Future<void> _emptyTrash(int count) async {
    final ok = await _confirm(
      title: context.l10n.trashEmptyTitle,
      message: context.l10n.trashEmptyMessage(count),
      action: context.l10n.trashEmpty,
    );
    if (!ok || !mounted) return;
    setState(() => _emptying = count);
    try {
      await _run(() async => _api?.emptyTrash(), context.l10n.trashEmptied);
    } finally {
      if (mounted) setState(() => _emptying = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return AppShell(
      currentIndex: 3,
      onRefresh: _reload,
      child: ContentPanel(
        child: FutureBuilder<_TrashData>(
          future: _future,
          builder: (context, snapshot) {
            final items = snapshot.data?.items ?? const <LvTrashItem>[];
            final usage = snapshot.data?.usage;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: colorScheme.outlineVariant),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.l10n.trashTitle,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (items.isNotEmpty)
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _emptyTrash(items.length),
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.error,
                          ),
                          icon: const Icon(Icons.delete_sweep_outlined),
                          label: Text(context.l10n.trashEmpty),
                        ),
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: context.l10n.historyRefreshTooltip,
                        onPressed: _reload,
                      ),
                    ],
                  ),
                ),
                if (usage != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                    child: Text(
                      context.l10n.historySetByAdmin(
                        retentionRuleText(
                          usage.policy,
                          hasQuota: usage.hasQuota,
                        ),
                      ),
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                Expanded(child: _body(context, snapshot, items)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AsyncSnapshot<_TrashData> snapshot,
    List<LvTrashItem> items,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return PanelMessage(
        icon: Icons.error_outline,
        message: context.l10n.trashLoadFailed(
          friendlyErrorMessage(snapshot.error!),
        ),
        details: '${snapshot.error}',
        action: OutlinedButton(
          onPressed: _reload,
          child: Text(context.l10n.commonTryAgain),
        ),
      );
    }
    if (_emptying != null) {
      return PanelMessage(
        icon: Icons.delete_sweep_outlined,
        message: context.l10n.trashEmptying(_emptying!),
      );
    }
    if (items.isEmpty) {
      return PanelMessage(
        icon: Icons.delete_outline,
        message: context.l10n.trashEmptyState,
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    Widget row(LvTrashItem item) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(
            Icons.insert_drive_file_outlined,
            color: colorScheme.onSurfaceVariant,
          ),
          title: Text(
            _name(item.path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              _where(item),
              context.l10n.trashDeletedAgo(relativeTimePtBr(item.latestTaken)),
              context.l10n.historyVersionCount(item.versions),
              formatFileSize(item.latestSize),
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Restaurar is why people come here; Excluir definitivamente
              // stays quiet (its confirmation is where it turns red).
              FilledButton.tonal(
                onPressed: _busy ? null : () => _restore(item),
                child: Text(context.l10n.historyRestore),
              ),
              const SizedBox(width: 4),
              TextButton(
                onPressed: _busy ? null : () => _purge(item),
                style: TextButton.styleFrom(
                  foregroundColor: colorScheme.onSurfaceVariant,
                ),
                child: Text(context.l10n.trashPurge),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colorScheme.outlineVariant),
      ],
    );
    // One height for every row (one-line title and subtitle): the list
    // places a row by arithmetic. With rows measured one by one, dragging
    // the scrollbar through 70 thousand of them froze the app.
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: items.length,
      prototypeItem: row(items.first),
      itemBuilder: (context, index) => row(items[index]),
    );
  }
}
