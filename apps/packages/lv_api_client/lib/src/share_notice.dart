import 'dart:convert';
import 'dart:io';

import 'models/file_entry.dart';

/// What others shared with me since the last look: the items at the root of
/// my files that came by a share ([FileEntry.sharedGrantId]) and were not
/// there before. The ones seen are kept in [store]; the very first look
/// only records them, so an old share never shows up as news.
///
/// Shared by both apps (the desktop notifies with the system's own
/// notification, the phone with a bar on Arquivos) because the rule is the
/// server's, not a platform's: a grant id not seen before is news, and one
/// re-shared gets a new id, so it is news again. Each app brings its own
/// [store] file and its own words.
class NewShareCheck {
  NewShareCheck({required this.listRoot, required this.store});

  final Future<FileEntry> Function() listRoot;
  final File store;

  Future<List<FileEntry>> check() async {
    final shared = (await listRoot()).items
        .where((i) => i.sharedGrantId != null)
        .toList();
    final ids = [for (final i in shared) i.sharedGrantId!];
    Set<int>? seen;
    try {
      if (store.existsSync()) {
        seen = {
          for (final v in jsonDecode(store.readAsStringSync()) as List)
            v as int,
        };
      }
    } catch (_) {
      seen = null; // Unreadable: start over, quietly.
    }
    try {
      store.parent.createSync(recursive: true);
      store.writeAsStringSync(jsonEncode(ids));
    } catch (_) {}
    if (seen == null) return const [];
    return [
      for (final i in shared)
        if (!seen.contains(i.sharedGrantId)) i,
    ];
  }
}
