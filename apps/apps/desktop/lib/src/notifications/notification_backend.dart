/// How a system shows a notification. One interface with one implementation
/// per system, so every caller keeps using [DesktopNotifier] and no screen
/// ever asks which system it is on.
abstract interface class NotificationBackend {
  /// A plain popup — fire and forget.
  Future<void> notify({required String title, required String body});

  /// A popup with one button per entry of [actions] (label, what it does),
  /// in that order. Returns as soon as it is on screen; the callback runs
  /// later, if the button is pressed.
  Future<void> notifyWithActions({
    required String title,
    required String body,
    required List<(String, void Function())> actions,
  });

  /// Closes the notifications still waiting for a click — when the app quits,
  /// or restarts after an update: a click there would reach no one.
  void closeWaiting();
}

/// A system with no notifications (and what tests get by default): saying
/// nothing is always better than failing a sync because a popup could not be
/// shown.
class NoNotifications implements NotificationBackend {
  const NoNotifications();

  @override
  Future<void> notify({required String title, required String body}) async {}

  @override
  Future<void> notifyWithActions({
    required String title,
    required String body,
    required List<(String, void Function())> actions,
  }) async {}

  @override
  void closeWaiting() {}
}
