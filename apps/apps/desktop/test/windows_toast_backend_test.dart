import 'package:fbsync_desktop/src/notifications/windows_toast_backend.dart';
import 'package:flutter_test/flutter_test.dart';

/// The plugin never fills `NotificationResponse.id`: it builds every
/// response with payload, actionId and data and leaves the id null
/// (flutter_local_notifications_windows/lib/src/plugin/ffi.dart). Looking
/// the actions up by that null id meant **every button of every toast on
/// Windows did nothing at all**, in silence — found when a real update
/// notification was clicked, on 2026-11-12. So the notification's id travels
/// inside the button's own arguments, and this is what proves it round-trips.
void main() {
  test('a clicked button runs its own action, once', () {
    final backend = WindowsToastBackend();
    final ran = <String>[];
    backend.pendingActions[7] = [() => ran.add('ver'), () => ran.add('sync')];

    // Through the same symbol notifyWithActions writes, so the two ends
    // cannot drift apart without this failing.
    backend.runAction(WindowsToastBackend.actionArgument(7, 1));
    backend.runAction(WindowsToastBackend.actionArgument(7, 1));

    expect(ran, ['sync']);
  });

  test(
    'anything else is ignored, and keeps the actions for the real click',
    () {
      final backend = WindowsToastBackend();
      final ran = <String>[];
      backend.pendingActions[7] = [() => ran.add('ver')];

      // Another notification, a button out of range, the bare form the code
      // used to send, a body click with no button, and nothing at all.
      for (final actionId in ['9:a0', '7:a5', 'a0', '', null]) {
        backend.runAction(actionId);
      }
      expect(ran, isEmpty);

      backend.runAction(WindowsToastBackend.actionArgument(7, 0));
      expect(ran, ['ver']);
    },
  );
}
