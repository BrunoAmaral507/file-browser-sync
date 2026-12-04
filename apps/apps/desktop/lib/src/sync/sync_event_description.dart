import 'package:lv_api_client/lv_api_client.dart';

import '../widgets/sync_status_icon.dart' show folderStateLabels;
import '../l10n/l10n.dart';

/// A short, human-readable take (in the app's language) on a raw [LvSyncEvent] — shared
/// by ActivityScreen's on-screen feed and the desktop-notification listener
/// so the two never describe the same event differently.
class SyncEventDescription {
  const SyncEventDescription({required this.isError, required this.text});

  final bool isError;
  final String text;
}

/// A folder going idle is only worth reporting as a completed sync when it
/// arrives right after real work — a plain re-poll (idle→idle) or a wait
/// state finally giving up (scan-waiting/sync-waiting→idle) would otherwise
/// flood Atividade with a "concluded" line for every routine rescan.
const _activeSyncStates = {'syncing', 'scanning', 'sync-preparing'};

/// Returns an empty list for event types not worth surfacing to either
/// consumer above. A single event can expand into several entries — see
/// 'FolderErrors' below, one per failing file. [previousState] is that
/// folder's raw state right before this event, when known — only used to
/// decide whether a transition to "idle" reports a completed sync (see
/// [_activeSyncStates]); every other case ignores it.
///
/// [onThisDevice] says which Syncthing the event came from: the server's
/// feed (the default — the server applied a change, or its own folder
/// state moved) or this computer's own engine (a file arrived here). The
/// text names the place so "Atividade" reads as where things happened.
List<SyncEventDescription> describeSyncEvents(
  LvSyncEvent event, {
  String? previousState,
  bool onThisDevice = false,
}) {
  final s = appStrings;
  final where = onThisDevice ? s.eventOnThisDevice : s.eventOnServer;
  switch (event.type) {
    case 'ItemFinished':
      final rawItem = event.data['item'] as String?;
      if (rawItem == null) return const [];
      final item = displayItemPath(rawItem);
      final error = event.data['error'] as String?;
      final action = event.data['action'] as String? ?? 'update';
      if (error != null) {
        return [
          SyncEventDescription(
            isError: true,
            text: s.eventItemFailed(item, where, friendlySyncError(error)),
          ),
        ];
      }
      final done = action == 'delete'
          ? s.eventDeleted(where)
          : (onThisDevice ? s.eventReceivedHere : s.eventUpdatedOnServer);
      return [SyncEventDescription(isError: false, text: '$done: $item')];
    case 'StateChanged':
      final to = event.data['to'] as String?;
      if (to == null || to == 'scan-waiting') return const [];
      if (to == 'idle') {
        if (!_activeSyncStates.contains(previousState)) return const [];
        return [SyncEventDescription(isError: false, text: s.eventSyncDone)];
      }
      // In-between states (preparing, waiting, syncing, scanning) are
      // already live on the folder's own badge; as feed entries they only
      // buried the files that actually moved. Errors stay.
      if (to != 'error') return const [];
      final label = folderStateLabels[to]!;
      final error = event.data['error'] as String?;
      return [
        SyncEventDescription(
          isError: true,
          text: error != null
              ? '$label $where: ${friendlySyncError(error)}'
              : '$label $where',
        ),
      ];
    case 'FolderErrors':
      final errors = event.data['errors'] as List<dynamic>?;
      if (errors == null) return const [];
      return [
        for (final e in errors)
          SyncEventDescription(
            isError: true,
            text: s.eventFolderError(
              displayItemPath('${(e as Map<String, dynamic>)['path']}'),
              where,
              friendlySyncError(e['error'] as String? ?? ''),
            ),
          ),
      ];
    default:
      return const [];
  }
}

/// Decides how one folder's "file currently being transferred" tracker
/// (SyncFoldersScreen._currentItem, keyed by stFolderId) should change in
/// response to [event] — extracted as a pure function so the ItemStarted/
/// ItemFinished state transition is unit-testable without pumping a full
/// widget tree. [previousItem] is that folder's current value (null if
/// nothing in flight); the return value is the new value.
String? currentItemAfterEvent({
  required String? previousItem,
  required LvSyncEvent event,
}) {
  switch (event.type) {
    case 'ItemStarted':
      return (event.data['item'] as String?) ?? previousItem;
    case 'ItemFinished':
      // Only clear if it's still THIS item — a slow item that's still
      // mid-transfer shouldn't have its "syncing: x" line blanked out by
      // an unrelated, faster item finishing first.
      return event.data['item'] == previousItem ? null : previousItem;
    default:
      return previousItem;
  }
}

/// Picks the percentage to actually show for a folder's progress bar, given
/// this device's own completion ([local], from SyncthingLocalEngine's
/// default query) and the peer's completion ([peer], from the same engine
/// but querying the server's device ID — null if the server's device ID
/// isn't known yet).
///
/// Regression this exists for: a progress bar built from [local] alone
/// always read 100% — [local] is trivially ~100% for the whole transfer
/// while THIS device is the one SENDING a change (it already holds every
/// byte it's uploading; completion measures "how much of the data I need
/// do I have", not "how much have I pushed out"). [peer] is what actually
/// moves in that direction instead. Taking the smaller of the two shows
/// real progress regardless of which side (local download, or peer
/// upload-target) is the one genuinely still behind, with no need to know
/// the transfer's direction up front.
double effectiveCompletion({required double local, double? peer}) {
  if (peer == null) return local;
  return local < peer ? local : peer;
}
