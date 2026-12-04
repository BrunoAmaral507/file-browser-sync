import 'dart:convert';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';

/// How many background passes have failed in a row, and whether the user
/// has already been told about this run of failures.
class SyncFailureRecord {
  const SyncFailureRecord({this.consecutive = 0, this.warned = false});

  factory SyncFailureRecord.fromJson(Map<String, dynamic> json) =>
      SyncFailureRecord(
        consecutive: (json['consecutive'] as num?)?.toInt() ?? 0,
        warned: json['warned'] == true,
      );

  final int consecutive;

  /// Set once the notification is shown, so a sync that stays broken for a
  /// week does not post a notification every 15 minutes.
  final bool warned;

  Map<String, dynamic> toJson() => {
    'consecutive': consecutive,
    'warned': warned,
  };
}

/// A single failure is not worth a notification: the background task runs
/// on the network being up, the server may be restarting, and WorkManager
/// retries on its own. Three in a row is roughly 45 minutes of nothing
/// getting through — past the point where it is still "a blip".
const syncFailuresBeforeWarning = 3;

/// The record after a pass that either [failed] or succeeded. Pure, so the
/// rule above is testable without a device.
SyncFailureRecord nextFailureRecord(
  SyncFailureRecord current, {
  required bool failed,
}) {
  if (!failed) return const SyncFailureRecord();
  final consecutive = current.consecutive + 1;
  return SyncFailureRecord(
    consecutive: consecutive,
    warned: current.warned || consecutive >= syncFailuresBeforeWarning,
  );
}

/// Whether moving from [before] to [after] is the moment to notify — true
/// exactly once per run of failures, never on the way down.
bool shouldWarnAbout(SyncFailureRecord before, SyncFailureRecord after) =>
    after.warned && !before.warned;

/// Whether the notification standing on screen should be taken down.
bool shouldClearWarning(SyncFailureRecord before, SyncFailureRecord after) =>
    before.warned && !after.warned;

/// Tells the user, through a system notification, when the background sync
/// has been failing for a while. Before this the only trace a failure left
/// was `adb logcat`: the sync could be stopped for days — a changed
/// password, a server that never came back — and the phone would look
/// exactly like one that was up to date.
class SyncFailureNotice {
  SyncFailureNotice({FlutterLocalNotificationsPlugin? plugin, this.filePath})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const _notificationId = 1001;
  static const _channelId = 'sync_failures';

  final FlutterLocalNotificationsPlugin _plugin;

  /// Where the record lives; defaults to the app's support directory.
  /// Injected by the tests, which have no plugin platform to ask.
  final String? filePath;

  Future<File> _file() async {
    final path =
        filePath ??
        '${(await getApplicationSupportDirectory()).path}/sync_failures.json';
    return File(path);
  }

  Future<SyncFailureRecord> _read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const SyncFailureRecord();
      return SyncFailureRecord.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      // Unreadable or corrupt: start over rather than lose the pass.
      return const SyncFailureRecord();
    }
  }

  Future<void> _write(SyncFailureRecord record) async {
    try {
      final file = await _file();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(record.toJson()));
    } catch (_) {
      // Best effort: failing to remember is not worth failing the pass.
    }
  }

  /// Call after every background pass. [reason] is what went wrong, shown
  /// in the notification — a bare count could not tell "the wifi dropped"
  /// from "this file will never go through". Returns the new record.
  Future<SyncFailureRecord> record({
    required bool failed,
    String? reason,
  }) async {
    final before = await _read();
    final after = nextFailureRecord(before, failed: failed);
    await _write(after);
    try {
      if (shouldWarnAbout(before, after)) {
        await _show(after.consecutive, reason);
      } else if (shouldClearWarning(before, after)) {
        await _plugin.cancel(id: _notificationId);
      }
    } catch (_) {
      // No notification permission, or none of this is available in this
      // isolate: the record is what matters and is already written.
    }
    return after;
  }

  Future<void> _show(int consecutive, String? reason) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    await _plugin.show(
      id: _notificationId,
      title: appStrings.bgFailureTitle,
      body: reason == null
          ? appStrings.bgFailureBody(consecutive)
          : appStrings.bgFailureBodyWithReason(consecutive, _short(reason)),
      // O Android guarda o nome e a descrição do canal na primeira criação:
      // trocar o idioma depois renomeia o título e o corpo, não o canal.
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          appStrings.bgChannelName,
          channelDescription: appStrings.bgChannelDescription,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
      ),
    );
  }

  /// A notification body is not a log: keep it to one readable line.
  static String _short(String reason) {
    final line = reason.split('\n').first.trim();
    return line.length <= 120 ? line : '${line.substring(0, 117)}...';
  }

  /// Asks for the Android 13+ notification permission. Foreground only —
  /// there is no Activity in the WorkManager isolate to show a prompt.
  static Future<void> requestPermission() async {
    try {
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } catch (_) {
      // Denied, or an Android old enough not to ask: the sync itself does
      // not depend on this.
    }
  }
}
