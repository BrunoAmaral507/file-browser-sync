import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications_windows/flutter_local_notifications_windows.dart';

import 'notification_backend.dart';

/// Windows: a WinRT toast, which is what the system shows and keeps in the
/// Action Center. Buttons come back through the plugin's activation callback,
/// the same role the stdout of `notify-send` plays on Linux.
///
/// The plugin registers the app's own AppUserModelId under HKCU on
/// initialize, which is what makes toasts work for an app that is not
/// packaged — including from `flutter run`, with no Start Menu shortcut.
class WindowsToastBackend implements NotificationBackend {
  WindowsToastBackend();

  /// Must be the same id the runner sets with
  /// SetCurrentProcessExplicitAppUserModelID and the installer's shortcut
  /// carries, or the toast does not belong to this app as far as Windows is
  /// concerned.
  static const appUserModelId = 'io.github.brunoamaral507.filebrowsersync';

  /// Identifies this app's activation callback. Generated once and fixed
  /// forever: changing it orphans the toasts already in the Action Center.
  static const _guid = '0f4a6b1c-7e52-4b3a-9c6f-4d2f8b1a73e5';

  /// Built on first use, not in the constructor: the plugin opens its native
  /// DLL as soon as it exists, and that DLL is only next to the built app —
  /// not in a `flutter test` run, where this backend still gets created.
  FlutterLocalNotificationsWindows? _plugin;
  bool? _ready;
  var _nextId = 1;

  /// What each live toast's buttons do, by notification id. Dropped as soon
  /// as one is used or cancelled, so a long session does not pile them up.
  final Map<int, List<void Function()>> _actions = {};

  Future<bool> _ensureReady() async {
    final ready = _ready;
    if (ready != null) return ready;
    try {
      final plugin = _plugin ??= FlutterLocalNotificationsWindows();
      _ready = await plugin.initialize(
        settings: const WindowsInitializationSettings(
          appName: 'File Browser Sync',
          appUserModelId: appUserModelId,
          guid: _guid,
        ),
        // Inline so the response type stays inferred: the package does not
        // re-export it, and depending on the platform interface just to name
        // it would be a dependency for nothing.
        onDidReceiveNotificationResponse: (response) =>
            runAction(response.actionId),
      );
    } catch (_) {
      // Notifications are best-effort: a system that will not give us any is
      // never a reason to fail what the app was doing.
      _ready = false;
    }
    return _ready!;
  }

  /// What a button carries so the click can find it again: the plugin
  /// gives back only these `arguments`, never the notification's id.
  @visibleForTesting
  static String actionArgument(int id, int index) => '$id:a$index';

  /// Runs what the clicked button was registered for. [actionId] is the
  /// `arguments` of that button, as [actionArgument] wrote them.
  ///
  /// The notification id has to travel inside it because the plugin does not
  /// report one: it builds every response with `payload`, `actionId` and
  /// `data` and leaves `id` null
  /// (flutter_local_notifications_windows/lib/src/plugin/ffi.dart). Looking
  /// the actions up by that null id meant **every button of every toast on
  /// Windows did nothing at all**, in silence -- found when a real update
  /// notification was clicked, 2026-11-12.
  @visibleForTesting
  void runAction(String? actionId) {
    final parts = actionId?.split(':');
    if (parts == null || parts.length != 2 || !parts[1].startsWith('a')) {
      return;
    }
    final id = int.tryParse(parts[0]);
    final index = int.tryParse(parts[1].substring(1));
    final actions = _actions[id];
    if (actions == null || index == null || index >= actions.length) return;
    _actions.remove(id); // said once
    actions[index]();
  }

  /// What the live toasts' buttons do, for a test to seed: the plugin's own
  /// DLL is not there in `flutter test`, so nothing can be shown first.
  @visibleForTesting
  Map<int, List<void Function()>> get pendingActions => _actions;

  @override
  Future<void> notify({required String title, required String body}) async {
    if (!await _ensureReady()) return;
    try {
      await _plugin!.show(id: _nextId++, title: title, body: body);
    } catch (_) {
      // As above.
    }
  }

  @override
  Future<void> notifyWithActions({
    required String title,
    required String body,
    required List<(String, void Function())> actions,
  }) async {
    if (!await _ensureReady()) return;
    final id = _nextId++;
    try {
      _actions[id] = [for (final action in actions) action.$2];
      await _plugin!.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: WindowsNotificationDetails(
          actions: [
            for (var i = 0; i < actions.length; i++)
              WindowsAction(
                content: actions[i].$1,
                arguments: actionArgument(id, i),
              ),
          ],
        ),
      );
    } catch (_) {
      _actions.remove(id);
      await notify(title: title, body: body);
    }
  }

  /// Takes the pending toasts out of the Action Center: with the app gone, a
  /// button there would reach no one.
  @override
  void closeWaiting() {
    _actions.clear();
    if (_ready != true) return;
    try {
      _plugin?.cancelAll();
    } catch (_) {
      // Leaving a stale toast up is not worth failing the shutdown over.
    }
  }
}
