import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'sync_marker.dart';

/// Directory names never worth walking into looking for a synced folder.
/// `Android/` alone holds every app's private data and is enormous.
const _skipped = {'Android', '.thumbnails', '.trash', '.Trash', 'LOST.DIR'};

/// Finds the phone folders that carry a marker naming a folder of the
/// account, so a fresh install can offer to pick up where it left off
/// instead of presenting the person's own folder as somebody else's.
///
/// Returns folderId → path. When two folders claim the same id (a copy of
/// a synced folder, say), the shallower one wins — it is the more likely
/// original, and a tie has to be broken by something.
///
/// Bounded on purpose, because walking a phone's storage unbounded is a
/// way to freeze the app: it stops at [maxDepth], skips the directories
/// above, and gives up after [budget]. Giving up early just means the
/// person picks the folder by hand, which still works and now recognises
/// it. Caller must have checked "Acesso a todos os arquivos" first —
/// without it this silently sees almost nothing.
Future<Map<String, String>> findMarkedFolders(
  Directory root, {
  int maxDepth = 5,
  Duration budget = const Duration(seconds: 8),
}) async {
  final found = <String, String>{};
  final depthOf = <String, int>{};
  final deadline = DateTime.now().add(budget);

  // Breadth-first, so the shallow folders people actually pick (DCIM,
  // Documents, Download) are reached before the budget can run out deep
  // inside something.
  var level = <Directory>[root];
  for (var depth = 0; depth <= maxDepth && level.isNotEmpty; depth++) {
    final next = <Directory>[];
    for (final dir in level) {
      // Not isAfter: the Windows clock advances in ~15 ms steps, so with
      // a zero budget "now" equals the deadline and the scan would run
      // on past it. >= is also what "the budget is spent" means.
      if (!DateTime.now().isBefore(deadline)) return found;

      final marker = readSyncMarker(dir.path);
      final id = marker?.folderId;
      if (id != null && (depthOf[id] ?? 1 << 30) > depth) {
        found[id] = dir.path;
        depthOf[id] = depth;
      }

      if (depth == maxDepth) continue;
      final List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } on FileSystemException {
        // Unreadable (permissions, a volume that went away mid-walk):
        // skip it rather than abandon the whole scan.
        continue;
      }
      for (final entry in entries) {
        if (entry is! Directory) continue;
        final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (_skipped.contains(name) || name.startsWith('.')) continue;
        next.add(entry);
      }
    }
    level = next;
  }
  return found;
}

/// The root of the phone's shared storage, to scan from.
///
/// Derived from the app's own external directory rather than hardcoding
/// `/storage/emulated/0`: that one is right on most phones and wrong on
/// the ones that matter (a second user profile, a removable card). The
/// app's directory is always `<volume>/Android/data/<package>/files`, so
/// the volume is four levels up. Falls back to the usual path, and to null
/// off Android, where none of this applies.
Future<Directory?> externalStorageRoot() async {
  if (!Platform.isAndroid) return null;
  try {
    final own = await getExternalStorageDirectory();
    if (own != null) {
      var dir = own;
      for (var i = 0; i < 4; i++) {
        dir = dir.parent;
      }
      if (dir.existsSync() && dir.path.split('/').length > 2) return dir;
    }
  } catch (_) {
    // The plugin is unavailable (a test, another platform): fall through.
  }
  final fallback = Directory('/storage/emulated/0');
  return fallback.existsSync() ? fallback : null;
}
