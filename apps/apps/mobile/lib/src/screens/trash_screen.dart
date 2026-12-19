import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_ui/lv_ui.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../widgets/app_drawer.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/message_panel.dart';

/// The Lixeira: files deleted — on this phone, on another device or on the
/// web — still kept among the old versions, with Restaurar and Excluir
/// definitivamente. Same list as the desktop's TrashScreen and the web's SyncTrash.vue
/// (GET /api/sync/trash). Emptying is always a deliberate step here, never
/// part of deleting: a mistaken delete must not lose a file for good.
class TrashScreen extends ConsumerStatefulWidget {
  const TrashScreen({super.key});

  @override
  ConsumerState<TrashScreen> createState() => _TrashScreenState();
}

typedef _TrashData = ({
  List<LvTrashItem> items,
  LvVersionUsage? rule,
  LvDiskUsage? disk,
});

class _TrashScreenState extends ConsumerState<TrashScreen> {
  Future<_TrashData>? _future;
  bool _busy = false;

  /// Files being emptied, while the server works: the list gives way to a
  /// message — 70 thousand greyed rows read as "nothing happened".
  int? _emptying;

  SyncApi? get _api {
    final client = ref.read(sessionProvider).client;
    return client == null ? null : SyncApi(client);
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<_TrashData> _load() async {
    final api = _api;
    if (api == null) {
      return (items: const <LvTrashItem>[], rule: null, disk: null);
    }
    final items = await api.listTrash();
    LvVersionUsage? rule;
    LvDiskUsage? disk;
    try {
      rule = await api.retention();
      disk = await api.usage();
    } catch (_) {
      // Context only; the list is what matters.
    }
    return (items: items, rule: rule, disk: disk);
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
        title: Text(title),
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
    appStrings.trashRestored(_name(item.path)),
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
      appStrings.trashPurged(_name(item.path)),
    );
  }

  Future<void> _emptyTrash(int count) async {
    final ok = await _confirm(
      title: context.l10n.trashEmptyTitle,
      message: context.l10n.trashEmptyMessage(count),
      action: context.l10n.trashEmptyConfirm,
    );
    if (!ok || !mounted) return;
    setState(() => _emptying = count);
    try {
      await _run(() async => _api?.emptyTrash(), appStrings.trashEmptied);
    } finally {
      if (mounted) setState(() => _emptying = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_TrashData>(
      future: _future,
      builder: (context, snapshot) {
        final items = snapshot.data?.items ?? const <LvTrashItem>[];
        // A Lixeira é um destino de topo, como na web: o voltar do
        // Android leva para Arquivos em vez de sair do app.
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) context.go('/arquivos');
          },
          child: Scaffold(
            drawer: const AppDrawer(current: '/lixeira'),
            appBar: FbSyncAppBar(
              leading: const OpenDrawerButton(),
              title: context.l10n.trashTitle,
              actions: [
                if (items.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.delete_sweep_outlined),
                    tooltip: context.l10n.trashEmptyTooltip,
                    onPressed: _busy ? null : () => _emptyTrash(items.length),
                  ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: context.l10n.commonRefresh,
                  onPressed: _reload,
                ),
              ],
            ),
            body: _body(context, snapshot, items),
          ),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    AsyncSnapshot<_TrashData> snapshot,
    List<LvTrashItem> items,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return MessagePanel(
        icon: Icons.error_outline,
        message: context.l10n.trashLoadFailed(
          friendlyErrorMessage(snapshot.error!),
        ),
        action: OutlinedButton(
          onPressed: _reload,
          child: Text(context.l10n.commonRetry),
        ),
      );
    }
    final rule = snapshot.data?.rule;
    final disk = snapshot.data?.disk;
    // The reason to come here with a full quota: the Lixeira counts in it.
    final nearlyFull =
        disk != null &&
        disk.quota &&
        disk.total > 0 &&
        disk.used / disk.total >= 0.9 &&
        (rule?.policy.countsTowardQuota ?? false);
    final header = <Widget>[
      if (nearlyFull)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(LvTheme.radiusLarge),
          ),
          child: Text(
            context.l10n.trashQuotaWarning(
              formatFileSize(disk.used),
              formatFileSize(disk.total),
            ),
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onErrorContainer,
            ),
          ),
        ),
      if (rule != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            context.l10n.trashRuleByAdmin(
              retentionRuleText(rule.policy, hasQuota: rule.hasQuota),
            ),
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
    ];
    if (items.isEmpty || _emptying != null) {
      return ListView(
        children: [
          ...header,
          const SizedBox(height: 48),
          MessagePanel(
            icon: _emptying != null
                ? Icons.delete_sweep_outlined
                : Icons.delete_outline,
            message: _emptying != null
                ? context.l10n.trashEmptying(_emptying!)
                : context.l10n.trashNothingHere,
          ),
        ],
      );
    }
    Widget row(LvTrashItem item) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          // Two subtitle lines always: every row the same height.
          isThreeLine: true,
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
              context.l10n.trashDeletedAt(relativeTimePtBr(item.latestTaken)),
              formatFileSize(item.latestSize),
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          // Restaurar in sight (why people come here); Excluir
          // definitivamente one step away, behind ⋮.
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: _busy ? null : () => _restore(item),
                child: Text(context.l10n.trashRestore),
              ),
              PopupMenuButton<String>(
                enabled: !_busy,
                tooltip: context.l10n.commonOptions,
                onSelected: (_) => _purge(item),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'purge',
                    child: Text(context.l10n.trashPurge),
                  ),
                ],
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colorScheme.outlineVariant),
      ],
    );
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      // Lazy and one height for every row: a row is placed by arithmetic.
      // Measured one by one, 70 thousand rows froze a fast scroll.
      child: CustomScrollView(
        slivers: [
          SliverList.list(children: header),
          SliverPrototypeExtentList.builder(
            prototypeItem: row(items.first),
            itemCount: items.length,
            itemBuilder: (context, index) => row(items[index]),
          ),
        ],
      ),
    );
  }
}
