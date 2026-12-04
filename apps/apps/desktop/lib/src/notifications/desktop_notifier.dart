import 'dart:io';

import 'libnotify_backend.dart';
import 'notification_backend.dart';
import 'windows_toast_backend.dart';

/// Best-effort native desktop notification: `notify-send` on Linux, a WinRT
/// toast on Windows. The callers only ever see these three methods, so no
/// screen or notice knows which system it is on.
class DesktopNotifier {
  DesktopNotifier._();

  /// The one place that picks the system's way of notifying. A test can swap
  /// it for an in-memory backend instead of mocking a subprocess.
  static NotificationBackend backend = _forPlatform();

  static NotificationBackend _forPlatform() {
    if (Platform.isLinux) return LibnotifyBackend();
    if (Platform.isWindows) return WindowsToastBackend();
    return const NoNotifications();
  }

  /// Closes the notifications still waiting for a click — when the app
  /// quits, or restarts after an update: a click there would reach no one.
  static void closeWaiting() => backend.closeWaiting();

  static Future<void> notify({
    required String title,
    required String body,
  }) => backend.notify(title: title, body: body);

  /// A notification with one button; [onAction] runs if it is clicked.
  static Future<void> notifyWithAction({
    required String title,
    required String body,
    required String actionLabel,
    required void Function() onAction,
  }) => notifyWithActions(
    title: title,
    body: body,
    actions: [(actionLabel, onAction)],
  );

  /// Like [notifyWithAction], with one button per entry of [actions]
  /// (label, what it does), in that order.
  static Future<void> notifyWithActions({
    required String title,
    required String body,
    required List<(String, void Function())> actions,
  }) => backend.notifyWithActions(
    title: title,
    body: body,
    actions: actions,
  );
}
