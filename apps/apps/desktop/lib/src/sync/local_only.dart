import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';

import 'on_demand.dart' show escapeIgnorePath;

/// "Não baixar neste computador": subfolders a person keeps only on the
/// server (and the other devices), written as rooted lines ("/Filmes") in
/// THIS computer's own Syncthing rules (SyncthingLocalEngine.localIgnores) —
/// never the server's "Itens ignorados". Pure helpers, unit-tested.

/// Whether [path] (a tree node's rooted path, "/Filmes/2024") falls under
/// one of this computer's [rules] — the rule itself or anything inside it.
bool isLocalOnlyExcluded(String path, List<String> rules) {
  final escaped = escapeIgnorePath(path);
  for (final rule in rules) {
    if (!_rooted(rule)) continue; // only the rooted lines we write
    if (escaped == rule || escaped.startsWith('$rule/')) return true;
  }
  return false;
}

/// [rules] with [path] excluded (added once) or included again (its exact
/// line removed).
List<String> setLocalOnlyExcluded(
  List<String> rules,
  String path, {
  required bool excluded,
}) {
  // A rule is a pattern: "/Fotos [2024]" as it is ignored "/Fotos 2" and not
  // the folder itself. Older versions wrote it that way.
  final rule = escapeIgnorePath(path);
  final without = rules.where((r) => r != path && r != rule).toList();
  return excluded ? [...without, rule] : without;
}

/// How many subfolders this computer leaves on the server.
int localOnlyCount(List<String> rules) => rules.where(_rooted).length;

/// A rooted path line ("/Filmes") — not a "//" comment (the on-demand
/// rules start with one).
bool _rooted(String rule) => rule.startsWith('/') && !rule.startsWith('//');

/// Whether the copy of an excluded subfolder on this computer can be deleted
/// to free space: only when every file in it is on the server with the same
/// size — something that never reached the server would be lost.
class FreeSpacePlan {
  const FreeSpacePlan({
    required this.localBytes,
    required this.files,
    required this.notOnServer,
  });

  final int localBytes;

  /// Every file here, as it was when compared (relative path → stat).
  final Map<String, FileStat> files;

  int get localFiles => files.length;

  /// Relative paths (under the subfolder) missing on the server or with a
  /// different size there.
  final List<String> notOnServer;

  bool get safe => notOnServer.isEmpty;
  bool get nothingHere => localFiles == 0;
}

/// Compares the local copy at [localDir] with the server's tree [server]
/// for the same subfolder.
FreeSpacePlan planFreeSpace(Directory localDir, LvSyncTreeNode server) {
  final onServer = <String, LvSyncTreeNode>{};
  void walk(LvSyncTreeNode n, String prefix) {
    for (final e in n.entries) {
      final rel = prefix.isEmpty ? e.name : '$prefix/${e.name}';
      if (e.isDir) {
        walk(e, rel);
      } else {
        onServer[rel] = e;
      }
    }
  }

  walk(server, '');
  if (!localDir.existsSync()) {
    return const FreeSpacePlan(localBytes: 0, files: {}, notOnServer: []);
  }
  var bytes = 0;
  final files = <String, FileStat>{};
  final missing = <String>[];
  for (final entity in localDir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final rel = _relative(entity, localDir);
    // Syncthing's own bookkeeping, not the person's files.
    if (rel.split('/').any((s) => s.startsWith('.syncthing.'))) continue;
    final here = entity.statSync();
    files[rel] = here;
    bytes += here.size;
    final there = onServer[rel];
    final date = there?.modified;
    if (there == null ||
        there.size != here.size ||
        // The engines keep a file's date, so another one is another version.
        date != null &&
            here.modified.difference(date).abs() > const Duration(seconds: 2)) {
      missing.add(rel);
    }
  }
  return FreeSpacePlan(localBytes: bytes, files: files, notOnServer: missing);
}

String _relative(FileSystemEntity e, Directory dir) => e.path
    .substring(dir.path.length + 1)
    .replaceAll(Platform.pathSeparator, '/');

/// Deletes the copy at [localDir], but only the files still as [plan] saw
/// them: the question stayed on the screen, and what was saved meanwhile
/// exists nowhere else. Returns how many files stayed.
int deleteLocalCopy(Directory localDir, FreeSpacePlan plan) {
  var stayed = 0;
  final folders = <Directory>[];
  for (final e in localDir.listSync(recursive: true, followLinks: false)) {
    if (e is Directory) {
      folders.add(e);
      continue;
    }
    final rel = _relative(e, localDir);
    final now = e.statSync(), seen = plan.files[rel];
    if (rel.split('/').last.startsWith('.syncthing.') ||
        seen != null &&
            seen.size == now.size &&
            seen.modified == now.modified) {
      e.deleteSync();
    } else {
      stayed++;
    }
  }
  folders.sort((a, b) => b.path.length.compareTo(a.path.length));
  for (final d in [...folders, localDir]) {
    if (d.listSync().isEmpty) d.deleteSync();
  }
  return stayed;
}
