/// Computes the updated `.stignore` pattern list after toggling ignore
/// status for [path] (the exact rooted "/..." form a folder tree node's own
/// path already comes in) — extracted as a pure function so the right-click
/// "Ignorar"/"Parar de ignorar" action (sync_folders_screen.dart) is
/// unit-testable without a real session/SyncApi.
///
/// - Not currently ignored: appends [path] as a new rooted ignore line —
///   matches only that exact path (a leading "/" roots a pattern to the
///   folder root, see server/sync/ignoremask.go), not same-named
///   siblings elsewhere in the tree. Unless a "!path" line of ours is what
///   is keeping it in sync: then that line goes, because an ignore line
///   appended below it would never be reached.
/// - Currently ignored because [path] itself is already an exact pattern in
///   [current]: removes that line (undoes the click above).
/// - Currently ignored by something broader (e.g. an implicit pattern like
///   "*.tmp"): puts a negated "!path" line FIRST instead of guessing which
///   unrelated pattern to remove. Syncthing stops at the first pattern that
///   matches (lib/ignore/ignore.go Matcher.Match), so the negation only has
///   an effect above the pattern that is catching the file — appended at the
///   end it would be dead text and the file would stay ignored.
List<String> toggleIgnorePattern({
  required List<String> current,
  required String path,
  required bool currentlyIgnored,
}) {
  if (!currentlyIgnored) {
    if (current.contains('!$path')) {
      return List.of(current)..remove('!$path');
    }
    return [...current, path];
  }
  if (current.contains(path)) {
    return List.of(current)..remove(path);
  }
  return ['!$path', ...current];
}
