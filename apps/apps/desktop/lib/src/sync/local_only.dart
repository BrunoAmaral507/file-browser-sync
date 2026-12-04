import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';

/// "Não baixar neste computador": subfolders a person keeps only on the
/// server (and the other devices), written as rooted lines ("/Filmes") in
/// THIS computer's own Syncthing rules (SyncthingLocalEngine.localIgnores) —
/// never the server's "Itens ignorados". Pure helpers, unit-tested.

/// Whether [path] (a tree node's rooted path, "/Filmes/2024") falls under
/// one of this computer's [rules] — the rule itself or anything inside it.
bool isLocalOnlyExcluded(String path, List<String> rules) {
  for (final rule in rules) {
    if (!_rooted(rule)) continue; // only the rooted lines we write
    if (path == rule || path.startsWith('$rule/')) return true;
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
  final without = rules.where((r) => r != path).toList();
  return excluded ? [...without, path] : without;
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
    required this.localFiles,
    required this.notOnServer,
  });

  final int localBytes;
  final int localFiles;

  /// Relative paths (under the subfolder) missing on the server or with a
  /// different size there.
  final List<String> notOnServer;

  bool get safe => notOnServer.isEmpty;
  bool get nothingHere => localFiles == 0;
}

/// Compares the local copy at [localDir] with the server's tree [server]
/// for the same subfolder.
FreeSpacePlan planFreeSpace(Directory localDir, LvSyncTreeNode server) {
  final onServer = <String, int?>{};
  void walk(LvSyncTreeNode n, String prefix) {
    for (final e in n.entries) {
      final rel = prefix.isEmpty ? e.name : '$prefix/${e.name}';
      if (e.isDir) {
        walk(e, rel);
      } else {
        onServer[rel] = e.size;
      }
    }
  }

  walk(server, '');
  if (!localDir.existsSync()) {
    return const FreeSpacePlan(localBytes: 0, localFiles: 0, notOnServer: []);
  }
  var bytes = 0;
  var files = 0;
  final missing = <String>[];
  for (final entity in localDir.listSync(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final rel = entity.path
        .substring(localDir.path.length + 1)
        .replaceAll(Platform.pathSeparator, '/');
    // Syncthing's own bookkeeping, not the person's files.
    if (rel.split('/').any((s) => s.startsWith('.syncthing.'))) continue;
    final size = entity.lengthSync();
    files++;
    bytes += size;
    if (!onServer.containsKey(rel) || onServer[rel] != size) missing.add(rel);
  }
  return FreeSpacePlan(
    localBytes: bytes,
    localFiles: files,
    notOnServer: missing,
  );
}
