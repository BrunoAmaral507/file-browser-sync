import 'dart:convert';
import 'dart:io';

import 'activity_log.dart';

/// Keeps Atividade across restarts — it lived only in memory, so after a
/// restart (or an autostart straight into the background) the tab opened
/// empty, right when "what happened while I wasn't looking?" matters most.
/// One file per account, the most recent [maxEntries] within [maxAge].
/// Corrupt or missing files read as empty, never as an error.
class ActivityStore {
  ActivityStore(File file) : _file = Future.value(file);

  /// For a file whose directory is only known asynchronously
  /// (getApplicationSupportDirectory).
  ActivityStore.lazy(this._file);

  final Future<File> _file;

  static const maxEntries = 200;
  static const maxAge = Duration(days: 14);

  Future<List<ActivityEntry>> load({DateTime? now}) async {
    try {
      final file = await _file;
      if (!file.existsSync()) return const [];
      final cutoff = (now ?? DateTime.now()).subtract(maxAge);
      final list = jsonDecode(await file.readAsString()) as List<dynamic>;
      return [
        for (final raw in list)
          if (_fromJson(raw as Map<String, dynamic>) case final e?)
            if (e.time.isAfter(cutoff)) e,
      ].take(maxEntries).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(List<ActivityEntry> entries) async {
    try {
      final file = await _file;
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode([for (final e in entries.take(maxEntries)) _toJson(e)]),
      );
      await tmp.rename(file.path);
    } catch (_) {
      // Best-effort: Atividade still works for this session.
    }
  }

  static Map<String, dynamic> _toJson(ActivityEntry e) => {
    'time': e.time.toUtc().toIso8601String(),
    'isError': e.isError,
    'text': e.text,
    'folder': e.folderLabel,
  };

  static ActivityEntry? _fromJson(Map<String, dynamic> j) {
    final time = DateTime.tryParse(j['time'] as String? ?? '');
    final text = j['text'] as String?;
    if (time == null || text == null) return null;
    final isError = j['isError'] as bool? ?? false;
    return ActivityEntry(
      time: time.toLocal(),
      icon: activityIcon(text, isError: isError),
      isError: isError,
      text: text,
      folderLabel: j['folder'] as String?,
    );
  }
}
