import 'sync_marker.dart';
import 'sync_state_store.dart';

/// What linking a chosen phone folder to a server folder actually means.
///
/// Pure on purpose — no `dart:io`, no Flutter — so every branch can be
/// tested without standing up a folder picker, which is a platform
/// channel and cannot be driven from a unit test.
sealed class LinkDecision {
  const LinkDecision();
}

/// Nothing known about this folder: link it as usual.
class LinkFresh extends LinkDecision {
  const LinkFresh();
}

/// The folder's marker says it used to sync with this very folder of the
/// account. Pick up where it left off (see
/// PollingSyncEngine.resumeBaseline) instead of starting cold.
class LinkResume extends LinkDecision {
  const LinkResume(this.lastSyncAt);

  final DateTime lastSyncAt;
}

/// Another folder of the account is ALREADY syncing to this same phone
/// folder on this phone. Two syncs over one folder mix and duplicate
/// files, so this is worth stopping for even though nothing forbids it.
class LinkInUseHere extends LinkDecision {
  const LinkInUseHere(this.otherFolderId);

  final String otherFolderId;
}

/// The folder is INSIDE one that already syncs on this phone, or holds
/// one. Not a warning but a refusal: the inner files would go to the server
/// twice, through each folder, and a deletion in one would come back
/// through the other. The server refuses nested folders for the same
/// reason (Syncthing does not nest). An inner folder already syncs as part
/// of the outer one.
class LinkNested extends LinkDecision {
  const LinkNested(this.otherLocalPath);

  final String otherLocalPath;
}

/// The marker names a different folder of the account — the person
/// probably picked the wrong one. Continuing links without resuming:
/// whatever is in there belongs to something else.
class LinkMarkedForOther extends LinkDecision {
  const LinkMarkedForOther(this.otherFolderId);

  final String otherFolderId;
}

/// The marker was written against another server. Folder ids are only
/// unique per server, so its id tells us nothing here.
class LinkOtherServer extends LinkDecision {
  const LinkOtherServer(this.server);

  final String server;
}

/// Trailing slashes come and go from the directory picker, so paths are
/// compared without them.
String _normalize(String path) {
  var p = path.trim();
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return p;
}

/// Decides what linking [localPath] to [folderId] means. First match wins,
/// and the order matters: an in-use folder is a mistake worth catching
/// even when the marker would otherwise say "resume".
LinkDecision decideLink({
  required String folderId,
  required String localPath,
  required SyncMarker? marker,
  required Map<String, SyncFolderState> states,
  required String? serverUrl,
}) {
  final target = _normalize(localPath);
  for (final entry in states.entries) {
    if (entry.key == folderId) continue;
    final other = _normalize(entry.value.localPath);
    if (other == target) return LinkInUseHere(entry.key);
    if (target.startsWith('$other/') || other.startsWith('$target/')) {
      return LinkNested(entry.value.localPath);
    }
  }

  // No marker, or one from before markers said anything: an ordinary new
  // link, exactly as before.
  if (marker?.folderId == null) return const LinkFresh();

  if (serverUrl != null &&
      marker!.server != null &&
      marker.server != serverUrl) {
    return LinkOtherServer(marker.server!);
  }
  if (marker!.folderId != folderId) {
    return LinkMarkedForOther(marker.folderId!);
  }
  // Right folder, right server — but with no stamp of the last pass there
  // is nothing to measure "untouched since" against, so a cold start is
  // the only honest option.
  final last = marker.lastSyncAt;
  if (last == null) return const LinkFresh();
  return LinkResume(last);
}
