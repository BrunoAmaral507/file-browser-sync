import 'dart:async';
import 'dart:io';

import 'notification_backend.dart';

/// Linux: `notify-send` (part of libnotify, present on essentially every
/// Linux desktop) instead of a full plugin + platform channel just for a
/// fire-and-forget popup.
class LibnotifyBackend implements NotificationBackend {
  /// notify-send processes still waiting for a click on a button.
  final Set<Process> _waiting = {};

  /// Each waiting notify-send also kept the old AppImage mounted, which is
  /// why this matters beyond the stale click.
  @override
  void closeWaiting() {
    for (final p in _waiting) {
      p.kill();
    }
    _waiting.clear();
  }

  @override
  Future<void> notify({required String title, required String body}) async {
    try {
      await Process.run('notify-send', [title, body]);
    } catch (_) {
      // notify-send missing, or spawning it failed for some other reason —
      // never let a best-effort notification crash or block the sync flow.
    }
  }

  /// Where the desktop can't show buttons (or notify-send is too old for
  /// --action), the plain notification still says what happened.
  @override
  Future<void> notifyWithActions({
    required String title,
    required String body,
    required List<(String, void Function())> actions,
  }) async {
    try {
      final process = await Process.start('notify-send', [
        '--app-name=File Browser Sync',
        for (var i = 0; i < actions.length; i++)
          '--action=a$i=${actions[i].$1}',
        title,
        body,
      ]);
      process.stdout.transform(const SystemEncoding().decoder).listen((out) {
        final key = out.trim();
        for (var i = 0; i < actions.length; i++) {
          if (key == 'a$i') actions[i].$2();
        }
      });
      process.stderr.drain<void>();
      _waiting.add(process);
      unawaited(
        process.exitCode.then((code) {
          // Killed by closeWaiting (-15): no fallback popup.
          if (_waiting.remove(process) && code != 0) {
            notify(title: title, body: body);
          }
        }),
      );
    } catch (_) {
      await notify(title: title, body: body);
    }
  }
}
