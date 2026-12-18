import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';

/// Progress of what a folder is transferring right now, from what is still
/// missing (Syncthing's `needBytes`/`needItems`, polled every second) —
/// not Syncthing's `completion`, which is about the whole folder: 1 GB
/// arriving in a 100 GB folder started at 99% and crawled to 100%.
///
/// The batch's size is what was missing when it began plus whatever joined
/// halfway, so the bar only moves forward. Speed is smoothed over
/// the last samples, so one slow second doesn't swing the estimate.
class TransferProgress {
  TransferProgress({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  int _total = 0;
  int _need = 0;
  int _items = 0;
  bool _uploading = false;
  int? _lastNeed;
  DateTime? _lastAt;
  double? _speed; // bytes per second, smoothed

  /// Takes the latest sample. [needBytes]/[needItems]: what this side (or
  /// the server, for an upload — whichever is further behind) still lacks;
  /// [uploading] when it is the server's side.
  void add({
    required int needBytes,
    required int needItems,
    bool uploading = false,
  }) {
    final now = _clock();
    // Work that shows up halfway (Syncthing finds new files while it scans
    // in batches) adds to the total — what was done stays done, the bar
    // never steps back.
    if (_lastNeed != null && needBytes > _lastNeed!) {
      _total += needBytes - _lastNeed!;
    }
    if (needBytes > _total) _total = needBytes;
    if (_lastNeed != null && _lastAt != null) {
      final seconds = now.difference(_lastAt!).inMilliseconds / 1000;
      final moved = _lastNeed! - needBytes;
      if (seconds > 0 && moved >= 0) {
        final instant = moved / seconds;
        _speed = _speed == null ? instant : _speed! * 0.7 + instant * 0.3;
      }
    }
    _need = needBytes;
    _items = needItems;
    // Once nothing is missing both sides agree: keep the last direction.
    if (needBytes > 0) _uploading = uploading;
    _lastNeed = needBytes;
    _lastAt = now;
  }

  bool get hasData => _total > 0;

  /// 0..1 of this batch; null before anything is known to be missing.
  double? get fraction =>
      _total == 0 ? null : ((_total - _need) / _total).clamp(0.0, 1.0);

  int get doneBytes => _total - _need;
  int get totalBytes => _total;
  int get needItems => _items;

  /// Bytes per second, once there is a movement to measure.
  double? get speed => (_speed == null || _speed! < 1) ? null : _speed;

  Duration? get remaining {
    final s = speed;
    if (s == null || _need == 0) return null;
    return Duration(seconds: (_need / s).ceil());
  }

  /// True while what is moving goes to the server.
  bool get uploading => _uploading;

  /// "Recebendo 350,0 MB de 1,2 GB · 4,2 MB/s · ~3 min · faltam 12
  /// arquivos" — only the parts that are known.
  String describe() {
    final parts = <String>[
      _uploading
          ? appStrings.transferSending(
              formatFileSize(doneBytes),
              formatFileSize(totalBytes),
            )
          : appStrings.transferReceiving(
              formatFileSize(doneBytes),
              formatFileSize(totalBytes),
            ),
    ];
    final s = speed;
    if (s != null) parts.add('${formatFileSize(s.round())}/s');
    final r = remaining;
    if (r != null) parts.add(formatRemaining(r));
    if (_items > 0) {
      parts.add(appStrings.transferFilesLeft(_items));
    }
    // Each part stays whole ("300,0 MB" never breaks before "MB"); a long
    // line wraps only between parts.
    return parts.map((p) => p.replaceAll(' ', '\u00a0')).join(' · ');
  }
}

/// "~40 s", "~3 min", "~1 h 20 min".
String formatRemaining(Duration d) {
  final s = d.inSeconds;
  if (s < 60) return '~${s < 5 ? 5 : (s / 5).ceil() * 5} s';
  final m = (s / 60).ceil();
  if (m < 60) return '~$m min';
  final h = m ~/ 60;
  final rest = m % 60;
  return rest == 0 ? '~$h h' : '~$h h $rest min';
}
