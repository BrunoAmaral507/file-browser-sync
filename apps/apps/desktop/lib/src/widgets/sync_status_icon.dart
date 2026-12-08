import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// Turns the raw state (in English) that a real Syncthing StateChanged event
/// carries in its "to" field into the label shown to the user — the single
/// source of truth for that label, used both by [SyncStatusVisual.forFolder]
/// (which picks icon and colour from the SAME raw state) and for the text on
/// screen. This mapping used to live in `sync_folders_screen.dart` while the
/// icon/colour `switch` below compared against the already-translated label:
/// two places that had to be kept in step by hand, and editing one label
/// without remembering the other made that state fall through to `default`
/// (the grey "waiting" icon) silently, with no compile error.
/// Same vocabulary as the web (`frontend/src/utils/syncStatus.ts` plus
/// `sync.state*` in pt-br.json) — a state this map does not know becomes
/// "Estado indisponível", never the raw English name. A getter, in the
/// app's current language ([appStrings]).
Map<String, String> get folderStateLabels => {
  'idle': appStrings.stateIdle,
  'scanning': appStrings.stateScanning,
  'scan-waiting': appStrings.stateScanWaiting,
  'sync-preparing': appStrings.stateSyncPreparing,
  'sync-waiting': appStrings.stateSyncWaiting,
  'syncing': appStrings.stateSyncing,
  'error': appStrings.stateError,
};

/// The look (icon, colour and label) of a folder's sync state, in the spirit
/// of the coloured badge ownCloud/Nextcloud Desktop overlays on each folder
/// icon (green = up to date, amber = paused or in progress, red = error) —
/// rather than one fixed, neutral icon.
class SyncStatusVisual {
  const SyncStatusVisual({
    required this.icon,
    required this.color,
    required this.label,
    this.loading = false,
  });

  final IconData icon;
  final Color color;
  final String label;

  /// True only for a folder no StateChanged event (nor the one-shot
  /// [SyncApi.folderStatus] seed) has reported on yet — a genuinely short
  /// window (see SyncFoldersScreen._seedLiveState), so a spinner is a more
  /// honest badge than a static "success" checkmark in a color that
  /// otherwise means nothing in this palette.
  final bool loading;

  /// [liveState] is the RAW state (in English, e.g. "syncing", "idle") from a
  /// real StateChanged event, or null when no event has arrived yet for this
  /// folder in this session.
  factory SyncStatusVisual.forFolder({
    required ColorScheme colorScheme,
    required bool paused,
    required String? liveState,
    bool diskMissing = false,
    bool quotaFull = false,
    int conflicts = 0,
    int fileErrors = 0,
    bool unavailable = false,
    bool serverUnreachable = false,
  }) {
    // Ranked above "paused", as on the web: a missing disk is the most
    // important thing to know about the folder — the server has stopped
    // syncing it until the disk comes back.
    if (diskMissing) {
      return SyncStatusVisual(
        icon: Icons.usb_off,
        color: colorScheme.error,
        label: appStrings.stateDiskMissing,
      );
    }
    // Not a pause the owner chose: the server stopped it because the quota
    // is full, and it comes back on its own once there is room.
    if (quotaFull) {
      return SyncStatusVisual(
        icon: Icons.storage,
        color: colorScheme.error,
        label: appStrings.stateQuotaFull,
      );
    }
    if (paused) {
      return SyncStatusVisual(
        icon: Icons.pause_circle,
        color: colorScheme.tertiary,
        label: appStrings.statePaused,
      );
    }
    if (liveState == 'error') {
      return SyncStatusVisual(
        icon: Icons.error,
        color: colorScheme.error,
        label: folderStateLabels['error']!,
      );
    }
    // Syncthing keeps the folder "idle" while some files fail to sync —
    // without this the card read "Em dia" with a file stuck (same rule as
    // the web's syncVisual).
    if (fileErrors > 0) {
      return SyncStatusVisual(
        icon: Icons.error,
        color: colorScheme.error,
        label: appStrings.stateFileErrors(fileErrors),
      );
    }
    if (conflicts > 0) {
      return SyncStatusVisual(
        icon: Icons.warning,
        color: colorScheme.tertiary,
        label: appStrings.stateConflicts(conflicts),
      );
    }
    // The state shown is the server's; with this computer unable to reach
    // it, "Em dia" there says nothing about the files here.
    if (serverUnreachable) {
      return SyncStatusVisual(
        icon: Icons.cloud_off,
        color: colorScheme.tertiary,
        label: appStrings.stateServerUnreachable,
      );
    }
    final label = liveState == null ? null : folderStateLabels[liveState];
    switch (liveState) {
      case 'syncing':
      case 'scanning':
      case 'sync-preparing':
      case 'sync-waiting':
      case 'scan-waiting':
        return SyncStatusVisual(
          icon: Icons.sync,
          color: colorScheme.tertiary,
          label: label!,
        );
      case 'idle':
        return SyncStatusVisual(
          icon: Icons.check_circle,
          color: colorScheme.secondary,
          label: label!,
        );
      case null when !unavailable:
        return SyncStatusVisual(
          icon: Icons.check_circle_outline,
          color: colorScheme.onSurfaceVariant,
          label: appStrings.stateChecking,
          loading: true,
        );
      default:
        // The query failed, or Syncthing reported a state this version does
        // not know: say so honestly rather than showing the raw name.
        return SyncStatusVisual(
          icon: Icons.help_outline,
          color: colorScheme.onSurfaceVariant,
          label: appStrings.stateUnavailable,
        );
    }
  }
}

/// The folder glyph's colour. In the dark theme `primary` is the brand's
/// TEXT tone (#8FA9BD, pale — a whole column of folders read as disabled);
/// a third of the way from the brand surface toward it keeps the slate
/// blue of the identity and still clears 3:1 on the cards. The light
/// theme's primary already is that slate.
Color folderTint(ColorScheme colorScheme) =>
    colorScheme.brightness == Brightness.dark
    ? Color.lerp(colorScheme.primaryContainer, colorScheme.primary, 0.35)!
    : colorScheme.primary;

/// A folder icon with the status badge overlaid in the corner — the same
/// visual pattern ownCloud/Nextcloud Desktop uses for each row of its folder
/// list.
class SyncFolderIcon extends StatelessWidget {
  const SyncFolderIcon({
    super.key,
    required this.visual,
    this.size = 40,
    this.virtual = false,
  });

  final SyncStatusVisual visual;
  final double size;

  /// A folder with "Arquivos virtuais": a cloud inside the folder, so it
  /// differs from one kept whole here at a glance.
  final bool virtual;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final badgeSize = size * 0.4;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(Icons.folder, size: size * 0.9, color: folderTint(colorScheme)),
          if (virtual)
            Positioned(
              left: size * 0.27,
              top: size * 0.34,
              child: Icon(
                Icons.cloud,
                size: size * 0.36,
                color: colorScheme.surface,
              ),
            ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                shape: BoxShape.circle,
              ),
              child: visual.loading
                  ? SizedBox(
                      width: badgeSize,
                      height: badgeSize,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: visual.color,
                      ),
                    )
                  : Icon(visual.icon, size: badgeSize, color: visual.color),
            ),
          ),
        ],
      ),
    );
  }
}
