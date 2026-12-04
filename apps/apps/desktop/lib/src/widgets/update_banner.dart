import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../desktop/background_controller.dart';
import '../l10n/l10n.dart';
import '../update/app_update.dart';

/// "Nova versão disponível" over every tab (see AppUpdateNotifier); gone
/// when there is nothing to say.
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(appUpdateProvider);
    final version = update.installer?.version;
    if (update.phase == AppUpdatePhase.none || version == null) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    final notifier = ref.read(appUpdateProvider.notifier);
    final l10n = context.l10n;
    // The theme's filled button is the bar's own color: it read as plain
    // text. Inverted here so the action stands out.
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: colorScheme.onPrimaryContainer,
      foregroundColor: colorScheme.primaryContainer,
    );
    final later = TextButton(
      style: TextButton.styleFrom(
        foregroundColor: colorScheme.onPrimaryContainer,
      ),
      onPressed: notifier.later,
      child: Text(
        update.phase == AppUpdatePhase.failed
            ? l10n.commonClose
            : l10n.updateBannerLater,
      ),
    );
    final (text, buttons) = switch (update.phase) {
      AppUpdatePhase.downloading => (
        update.progress == null
            ? l10n.updateBannerDownloading(version)
            : l10n.updateBannerDownloadingPct(
                version,
                (update.progress! * 100).round(),
              ),
        <Widget>[],
      ),
      // Windows: nothing to do, and no time to click anyway — the app closes
      // so the installer can replace its files, then comes back on its own.
      AppUpdatePhase.installing => (
        l10n.updateBannerInstalling(version),
        <Widget>[],
      ),
      AppUpdatePhase.installed => (
        l10n.updateBannerInstalled(version),
        [
          FilledButton(
            style: buttonStyle,
            onPressed: () => restartApp(ref),
            child: Text(l10n.updateBannerRestartNow),
          ),
        ],
      ),
      AppUpdatePhase.failed => (
        update.message ?? l10n.updateBannerAvailable(version),
        [later],
      ),
      _ => (
        update.message ?? l10n.updateBannerAvailable(version),
        [
          later,
          const SizedBox(width: 8),
          FilledButton(
            style: buttonStyle,
            onPressed: notifier.install,
            // After a failed or cancelled try the message says why.
            child: Text(
              update.message == null
                  ? l10n.updateBannerUpdate
                  : l10n.commonTryAgain,
            ),
          ),
        ],
      ),
    };
    return Container(
      width: double.infinity,
      color: colorScheme.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.system_update_alt, color: colorScheme.onPrimaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: colorScheme.onPrimaryContainer),
            ),
          ),
          if (update.phase == AppUpdatePhase.downloading ||
              update.phase == AppUpdatePhase.installing)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: update.progress,
                color: colorScheme.onPrimaryContainer,
              ),
            ),
          ...buttons,
        ],
      ),
    );
  }
}
