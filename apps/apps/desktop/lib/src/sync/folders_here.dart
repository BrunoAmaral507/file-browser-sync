import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';

/// The one rule that splits the two folder screens.
///
/// A folder of the account runs on THIS computer when the local Syncthing
/// has it registered — [localPaths] is `SyncthingLocalEngine.folderPaths()`,
/// keyed by stFolderId. The server cannot answer this: it keeps folders and
/// paired devices as unrelated lists, and its own Syncthing config only
/// records which devices *may* have a folder (every device of the owner,
/// plus the guests'), not which one took it.
///
/// Hence also why nothing names the other device: there is no such fact to
/// read. The screens say "não está neste computador" and stop there.
bool folderIsHere(LvSyncFolder folder, Map<String, String> localPaths) =>
    localPaths.containsKey(folder.stFolderId);

/// What SyncFoldersScreen lists.
List<LvSyncFolder> foldersHere(
  List<LvSyncFolder> all,
  Map<String, String> localPaths,
) => [
  for (final f in all)
    if (folderIsHere(f, localPaths)) f,
];

/// What OtherDevicesScreen lists — the exact complement, so a folder is
/// always in one screen and never in both.
List<LvSyncFolder> foldersElsewhere(
  List<LvSyncFolder> all,
  Map<String, String> localPaths,
) => [
  for (final f in all)
    if (!folderIsHere(f, localPaths)) f,
];

/// Registered on this computer and gone from the account. None when the
/// account comes back empty: that is also what a server just rebuilt looks
/// like, and every folder would be unlinked.
List<String> leftoverFolders(
  List<LvSyncFolder> account,
  Map<String, String> localPaths,
) {
  if (account.isEmpty) return const [];
  final known = {for (final f in account) f.stFolderId};
  return [
    for (final id in localPaths.keys)
      if (!known.contains(id)) id,
  ];
}

/// The folder already synced here that [localPath] is, sits inside or holds
/// (its path), or null. Two syncs over one folder send each file to two
/// places on the server, and a deletion comes back through the other. The
/// Android app refuses it too (LinkNested). [except]: the folder being linked.
String? overlappingFolder(
  String localPath,
  Map<String, String> localPaths, {
  String? except,
  bool? windows,
}) {
  String norm(String p) {
    if (windows ?? Platform.isWindows) {
      p = p.replaceAll('\\', '/').toLowerCase();
    }
    return '${p.replaceAll(RegExp(r'/+$'), '')}/';
  }

  final wanted = norm(localPath);
  for (final MapEntry(:key, :value) in localPaths.entries) {
    if (key == except) continue;
    final there = norm(value);
    if (wanted.startsWith(there) || there.startsWith(wanted)) return value;
  }
  return null;
}
