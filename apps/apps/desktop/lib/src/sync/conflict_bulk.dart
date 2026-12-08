/// "Resolver todos" on the Conflicts screen: which side each conflict keeps.
enum ConflictBulk { newest, here, elsewhere }

/// True = keep the conflicting copy, false = keep the current version,
/// null = leave this one for the person to choose.
///
/// [currentEditedBy] is the short device ID in the copy's name: Syncthing
/// names the copy after whoever edited the version that WON (the current
/// one — `moveForConflict(name, file.ModifiedBy)` in folder_sendrecv.go).
/// So when that is this computer, the copy came from elsewhere; when it is
/// someone else, the copy may be from here or from a third device, and is
/// never guessed.
bool? conflictBulkKeepsCopy(
  ConflictBulk mode, {
  required DateTime? currentModified,
  required DateTime? copyModified,
  required String? currentEditedBy,
  required String? myShortId,
}) {
  switch (mode) {
    case ConflictBulk.newest:
      if (copyModified == null) return null;
      // Original gone: it was deleted after the conflict (Syncthing never
      // makes a copy for "edited vs deleted"), so the deletion is the newest
      // change. Discarding moves the copy to the Lixeira, not away.
      if (currentModified == null) return false;
      return copyModified.isAfter(currentModified);
    case ConflictBulk.here:
      if (myShortId == null || currentEditedBy == null) return null;
      return currentEditedBy == myShortId ? false : null;
    case ConflictBulk.elsewhere:
      if (myShortId == null || currentEditedBy == null) return null;
      return currentEditedBy == myShortId;
  }
}
