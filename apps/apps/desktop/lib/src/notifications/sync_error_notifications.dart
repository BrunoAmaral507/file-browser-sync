import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../preferences/preferences_provider.dart';
import '../activity/activity_log.dart';
import '../session/session_provider.dart';
import 'desktop_notifier.dart';
import '../l10n/l10n.dart';

/// Wraps the whole app: notifies sync errors for as long as the user is
/// logged in and opted in via Preferências (AccountScreen), no matter which
/// tab (or none — e.g. minimized) is showing.
class SyncErrorNotifications extends ConsumerStatefulWidget {
  const SyncErrorNotifications({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SyncErrorNotifications> createState() =>
      _SyncErrorNotificationsState();
}

class _SyncErrorNotificationsState
    extends ConsumerState<SyncErrorNotifications> {
  /// Notifies about the error entries the session's activity log just
  /// gained — the same feed Atividade shows, so a failure on THIS computer
  /// (its own engine) notifies too, not only one the server reported.
  void _onActivity(ActivityLogState? previous, ActivityLogState next) {
    final session = ref.read(sessionProvider);
    if (!session.isLoggedIn) return;
    if (!ref.read(appPreferencesProvider).notifyOnSyncError) return;
    final errors = next.addedSince(previous).where((e) => e.isError).toList();
    if (errors.isEmpty) return;
    DesktopNotifier.notify(
      title: appStrings.notifSyncErrorTitle,
      body: errors.length == 1
          ? '${errors.single.folderLabel ?? appStrings.notifSyncErrorFolder}: '
                '${errors.single.text}'
          : appStrings.notifSyncErrorMany(
              errors.length,
              errors.first.folderLabel ?? appStrings.notifSyncErrorSomeFolder,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Also what keeps the activity log collecting for the whole session,
    // whichever tab is showing (see activityLogProvider).
    ref.listen(activityLogProvider, _onActivity);
    // Loaded from disk asynchronously on first read: keep it alive from
    // app start, or the first error of a session reads the default (off)
    // and is never notified.
    ref.listen(appPreferencesProvider, (previous, next) {});
    return widget.child;
  }
}
