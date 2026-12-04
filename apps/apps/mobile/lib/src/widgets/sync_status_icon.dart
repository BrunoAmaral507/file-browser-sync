import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

import '../sync/sync_state_store.dart' show SyncFolderState;

/// The look (icon, colour and label) of a synced folder's state, in the
/// spirit of the coloured badge ownCloud/Nextcloud Android overlays on each
/// folder icon. Simpler than the desktop equivalent
/// (`apps/desktop/lib/src/widgets/sync_status_icon.dart`): mobile uses
/// `PollingSyncEngine`, with no local Syncthing running (see
/// docs/arquitetura.md), so there is no real-time event feed carrying states
/// like "scanning" or "syncing" — only whether the folder is paused.
class SyncStatusVisual {
  const SyncStatusVisual({
    required this.icon,
    required this.color,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String label;

  /// [state] is this phone's record for the folder (sync_state_store.dart),
  /// with lastSyncAt null until the first real attempt. Green "Em dia" —
  /// the web's word — only after an attempt that worked; before that the
  /// folder used to read a green "Ativa" while nothing had ever been sent.
  ///
  /// Required: only a folder this phone syncs gets a badge at all. A folder
  /// of the account that is not here has no state and no status — it lives
  /// on SyncFoldersScreen, which says so in words.
  factory SyncStatusVisual.forFolder({
    required ColorScheme colorScheme,
    required bool paused,
    required SyncFolderState state,
    bool diskMissing = false,
  }) {
    // Pausada pelo monitor de disco do servidor (`pausedReason ==
    // "disk-missing"`): mesmo rótulo da web, acima de "Pausada". Os textos
    // vêm de appStrings: a fábrica não recebe um BuildContext (só o
    // ColorScheme), e é chamada durante o build, com o idioma já aplicado.
    if (diskMissing) {
      return SyncStatusVisual(
        icon: Icons.usb_off,
        color: colorScheme.error,
        label: appStrings.statusDiskMissing,
      );
    }
    if (paused) {
      return SyncStatusVisual(
        icon: Icons.pause_circle,
        color: colorScheme.tertiary,
        label: appStrings.statusPaused,
      );
    }
    if (state.waitingConnection) {
      return SyncStatusVisual(
        icon: Icons.cloud_off,
        color: colorScheme.onSurfaceVariant,
        label: appStrings.statusWaitingConnection,
      );
    }
    if (state.lastSyncAt == null) {
      return SyncStatusVisual(
        icon: Icons.schedule,
        color: colorScheme.onSurfaceVariant,
        label: appStrings.statusWaitingFirst,
      );
    }
    if (state.lastSyncFailed) {
      return SyncStatusVisual(
        icon: Icons.error,
        color: colorScheme.error,
        label: appStrings.statusLastFailed,
      );
    }
    return SyncStatusVisual(
      icon: Icons.check_circle,
      color: colorScheme.secondary,
      label: appStrings.statusUpToDate,
    );
  }
}

/// A folder icon with the status badge overlaid in the corner — the same
/// visual pattern ownCloud/Nextcloud Android uses for each row of its folder
/// list.
class SyncFolderIcon extends StatelessWidget {
  const SyncFolderIcon({super.key, required this.visual});

  final SyncStatusVisual visual;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 40,
      height: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(Icons.folder, size: 36, color: colorScheme.primary),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                shape: BoxShape.circle,
              ),
              child: Icon(visual.icon, size: 16, color: visual.color),
            ),
          ),
        ],
      ),
    );
  }
}
