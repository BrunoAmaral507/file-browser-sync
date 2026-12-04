import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import 'sync_activity.dart';

/// Keeps the app's network alive with the screen off while files move, by
/// means of an Android foreground service (TransferService.kt) and its
/// notification. Only for the open app's own passes: Android does not let a
/// background pass start one, and those continue where they stopped instead.
class TransferService {
  TransferService(this._activity, {DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _activity.addListener(_changed);
  }

  static const channel = MethodChannel('fbsync/transfer');

  /// Shorter than this and the notification would only flash.
  static const _after = Duration(seconds: 2);

  final SyncActivity _activity;
  final DateTime Function() _now;
  DateTime? _since;
  DateTime? _shownAt;

  void _changed() {
    final moving = _activity.local.values
        .where((a) => a.file != null)
        .firstOrNull;
    final now = _now();
    if (moving == null) {
      // Between two folders of the same pass the service stays.
      if (_activity.local.isNotEmpty) return;
      _since = null;
      final done = _activity.takeDone();
      if (_shownAt != null) {
        // What was being shown finished: say so, and let it stay until
        // dismissed (2026-12-02). A pass cut short says nothing.
        unawaited(
          done.isEmpty
              ? _call('hide')
              : _call('done', {
                  'channel': appStrings.transferChannel,
                  'title': appStrings.transferDoneTitle,
                  'text': done.length == 1
                      ? (done.single.$2
                            ? appStrings.transferDoneSent(done.single.$1)
                            : appStrings.transferDoneReceived(done.single.$1))
                      : appStrings.transferDoneMany(done.length),
                }),
        );
      }
      _shownAt = null;
      return;
    }
    final since = _since ??= now;
    if (now.difference(since) < _after) return;
    if (_shownAt case final at? when now.difference(at).inMilliseconds < 1000) {
      return;
    }
    _shownAt = now;
    unawaited(
      _call('show', {
        'channel': appStrings.transferChannel,
        'title': moving.upload
            ? appStrings.activityUploading(moving.file!)
            : appStrings.activityDownloading(moving.file!),
        'text': describeProgress(moving),
        'percent': moving.total <= 0 ? -1 : moving.done * 100 ~/ moving.total,
      }),
    );
  }

  void stop() {
    _activity.removeListener(_changed);
    if (_shownAt != null) unawaited(_call('hide'));
    _shownAt = null;
  }

  Future<void> _call(String method, [Object? args]) async {
    try {
      await channel.invokeMethod<void>(method, args);
    } on PlatformException {
      // Not allowed right now (the app is in the background, or the day's
      // allowance is used up): the transfer goes on without it.
    } on MissingPluginException {
      // Tests.
    }
  }
}

/// "420 MB de 1 GB · 4 MB/s"
String describeProgress(FolderActivity a) => [
  appStrings.activityAmount(formatFileSize(a.done), formatFileSize(a.total)),
  if (a.speed > 0) '${formatFileSize(a.speed)}/s',
].join(' · ');
