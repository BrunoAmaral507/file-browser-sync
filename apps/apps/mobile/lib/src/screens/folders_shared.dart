import 'package:flutter/material.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_ui/lv_ui.dart';

import '../l10n/l10n.dart';
import '../sync/link_decision.dart' show LinkNested;
import '../sync/sync_activity.dart';
import '../sync/sync_coordinator.dart' show SyncCoordinator;
import '../sync/sync_state_store.dart' show SyncFolderState;
import '../sync/transfer_service.dart' show describeProgress;

/// What both folder screens need: Arquivos (the folders this phone syncs)
/// and Sincronização (the ones in the account that it doesn't). The split
/// between them is a single test — `states.containsKey(folder.id)` — so the
/// list, the labels and the empty states are the same material seen from
/// two sides, and live here instead of being written twice.
typedef FoldersAndStates = (List<LvSyncFolder>, Map<String, SyncFolderState>);

String folderName(LvSyncFolder folder) =>
    folder.label.isEmpty ? folder.path : folder.label;

/// When this phone last ran a sync for the folder (foreground or
/// background) — persisted in SyncFolderState, so it survives restarts.
/// Null when there is nothing to add to the status itself. It follows the
/// status ("Em dia · há 5 min", "Erro na última sincronização · há 5 min").
String? lastSyncLine(SyncFolderState? state) {
  final at = state?.lastSyncAt;
  if (at == null) return null;
  return relativeTimePtBr(at);
}

/// A phone folder as people know it: "DCIM › Camera", not
/// "/storage/emulated/0/DCIM/Camera".
String phoneFolderLabel(String localPath) {
  final inner = localPath.replaceFirst(RegExp(r'^/storage/emulated/\d+/?'), '');
  if (inner.isEmpty) return appStrings.syncInternalStorage;
  return inner.split('/').where((s) => s.isNotEmpty).join(' › ');
}

class EmptyMessage extends StatelessWidget {
  const EmptyMessage({
    super.key,
    required this.icon,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// The Lixeira keeps the quota (nearly) full: how much it holds, and the way
/// to it. Emptying stays a deliberate step on the Lixeira screen.
class TrashQuotaBanner extends StatelessWidget {
  const TrashQuotaBanner({
    super.key,
    required this.text,
    required this.onOpenTrash,
  });

  final String text;
  final VoidCallback onOpenTrash;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(LvTheme.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            text,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: colorScheme.onErrorContainer),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onOpenTrash,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onErrorContainer,
              ),
              child: Text(context.l10n.syncOpenTrash),
            ),
          ),
        ],
      ),
    );
  }
}

/// A phone folder inside (or around) one that already syncs here is
/// refused, never "linked anyway": see [LinkNested].
Future<void> showNestedRefusal(BuildContext context, LinkNested decision) {
  final other = decision.otherLocalPath
      .split('/')
      .where((s) => s.isNotEmpty)
      .last;
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.block),
      title: Text(context.l10n.phoneNestedTitle),
      content: Text(context.l10n.phoneNestedMessage(other)),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.phoneNestedOk),
        ),
      ],
    ),
  );
}

/// Runs a pass without waiting for it, so a change just made shows here.
/// Failures are on the folder's own badge.
void syncSoon(SyncCoordinator? coordinator, LvSyncFolder folder) {
  if (coordinator == null || folder.paused) return;
  coordinator.syncFolder(folder).then((_) {}, onError: (_) {});
}

/// What [folderId] is syncing right now, inside the folder itself: the
/// bar used to live only on the list, so a file sent from in here showed
/// nothing at all (2026-12-01). Nothing while the folder is idle.
class FolderActivityBar extends StatelessWidget {
  const FolderActivityBar({
    super.key,
    required this.activity,
    required this.folderId,
  });

  final SyncActivity activity;
  final String folderId;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: activity,
    builder: (context, all, _) {
      final a = all[folderId];
      if (a == null) return const SizedBox.shrink();
      final l10n = context.l10n;
      final colorScheme = Theme.of(context).colorScheme;
      final textTheme = Theme.of(context).textTheme;
      final file = a.file;
      final status = file != null
          ? (a.upload
                ? l10n.activityUploading(file)
                : l10n.activityDownloading(file))
          : a.copying
          ? l10n.phoneCopying
          : a.queued
          ? l10n.activityQueued
          : l10n.syncInProgress;
      return Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (!a.queued) ...[
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: file != null && a.total > 0
                      ? (a.done / a.total).clamp(0, 1)
                      : null,
                  semanticsLabel: status,
                  color: colorScheme.secondary,
                  backgroundColor: colorScheme.outlineVariant,
                ),
              ],
              if (file != null && a.total > 0) ...[
                const SizedBox(height: 2),
                Text(
                  describeProgress(a),
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
