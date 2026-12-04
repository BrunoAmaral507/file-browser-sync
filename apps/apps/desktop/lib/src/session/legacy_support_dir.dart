import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// The application ID this app had before the 2026-10-27 rename. On Linux
/// path_provider derives the support directory straight from it, so the
/// rename moved every file the app keeps on this computer.
const legacyApplicationId = 'com.levia.levia_desktop';

/// Moves what a pre-rename install left behind into the directory this
/// build actually reads.
///
/// Everything the app keeps on this computer — the local Syncthing's
/// identity, its folder list and its index, plus preferences, the activity
/// log and which shares have already been seen — lives under
/// `getApplicationSupportDirectory()`, which on Linux is
/// `~/.local/share/<application id>`. The rename changed that ID, so a
/// build from before it kept all of that somewhere this build never looks.
///
/// The symptom is worse than losing settings. With no folder list, the one
/// rule that decides what runs on this computer (`folderIsHere`, over
/// `SyncthingLocalEngine.folderPaths()`) answers "none" for everything, so
/// folders that were syncing here move to the "Outros aparelhos" screen —
/// the computer looks like somebody else's — and the app pairs again as a
/// brand new device, leaving the real one behind on the server.
///
/// Keeping the old `.levia-paired-with-server` marker name readable (see
/// [SyncCoordinator]) was meant to cover the rename and cannot: that
/// marker only ever existed inside the OLD directory, which nothing was
/// looking in. The directory itself has to move, and this is the one place
/// that does it.
///
/// Rules it follows:
/// - Never overwrites. An entry the new directory already has is left
///   alone, so running this after the app has already made its own state
///   cannot destroy it. (It also makes the whole thing idempotent: the
///   second run finds everything taken and does nothing.)
/// - Never deletes the old directory. If a move half-finishes, or the
///   migration turns out to be wrong for somebody, their data is still
///   where it was.
/// - Never fails startup. A support directory that cannot be read is
///   already handled downstream by falling back to defaults; this must not
///   turn it into a crash.
///
/// Returns the names it moved, for the caller to log and for tests.
Future<List<String>> adoptLegacySupportDir({
  Directory? current,
  Directory? legacy,
}) async {
  // Linux only: path_provider builds the Windows path from the exe's
  // company/product strings, not the application ID, and no pre-rename
  // Windows installer was ever published.
  if (legacy == null && !Platform.isLinux) return const [];

  final Directory target;
  try {
    target = current ?? await getApplicationSupportDirectory();
  } catch (_) {
    return const [];
  }

  final source =
      legacy ??
      Directory(
        '${target.parent.path}${Platform.pathSeparator}$legacyApplicationId',
      );
  if (!source.existsSync() || source.path == target.path) return const [];

  final moved = <String>[];
  try {
    await target.create(recursive: true);
    for (final entity in source.listSync()) {
      final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
      final destination = '${target.path}${Platform.pathSeparator}$name';
      if (Directory(destination).existsSync() ||
          File(destination).existsSync()) {
        continue;
      }
      try {
        await entity.rename(destination);
        moved.add(name);
      } on FileSystemException {
        // Typically a cross-device rename (the old directory on another
        // mount). Leaving this entry behind is the safe outcome: the app
        // starts fresh for it rather than not starting at all.
        continue;
      }
    }
  } on FileSystemException {
    return moved;
  }
  return moved;
}
