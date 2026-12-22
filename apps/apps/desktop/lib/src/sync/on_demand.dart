import 'dart:convert';
import 'dart:io';

import 'package:lv_sync_engine/lv_sync_engine.dart';

/// "Só baixar o que eu abrir" (files on demand, ownCloud 10 style): in a
/// folder in this mode a file kept only on the server shows here as a small
/// placeholder, "relatorio.pdf.fbsync"; opening it downloads the real file.
///
/// Mechanism: this computer's own Syncthing rules (`.stignore`, never the
/// server's "Itens ignorados") ignore everything except the files kept
/// here — tested with two real Syncthing in 2026-10-23:
/// - an ignored file is neither downloaded nor uploaded, and deleting it
///   here is not sent to the server;
/// - "!/Docs/a.pdf" before "*" downloads that one file (its ignored parent
///   folder is created) and its changes go up;
/// - a new file on the server only shows up in the global index.
///
/// So the app adds to the rules every file that should be here: one opened
/// (hydrated), one created here (it has to go up), and everything under a
/// folder marked "Manter sempre neste computador". Placeholders are always
/// ignored. Pure helpers here; [OnDemandService] does the I/O.
const placeholderSuffix = '.fbsync';

/// The first line of the generated rules (Syncthing comment syntax).
const onDemandRulesHeader =
    '// File Browser Sync: só baixar o que eu abrir (gerado pelo app)';

/// What a folder in on-demand mode keeps here, saved per folder by this
/// computer (never on the server). Paths are relative to the folder, "/"
/// separated, no leading slash ("Docs/a.pdf") — Syncthing's own form.
class OnDemandState {
  OnDemandState({
    Set<String>? kept,
    Set<String>? pinned,
    Set<String>? placeholders,
    Set<String>? pendingDeletes,
  }) : kept = kept ?? {},
       pinned = pinned ?? {},
       placeholders = placeholders ?? {},
       pendingDeletes = pendingDeletes ?? {};

  factory OnDemandState.fromJson(Map<String, dynamic> json) {
    Set<String> read(String key) =>
        ((json[key] as List<dynamic>?) ?? const []).cast<String>().toSet();
    return OnDemandState(
      kept: read('kept'),
      pinned: read('pinned'),
      placeholders: read('placeholders'),
      pendingDeletes: read('pendingDeletes'),
    );
  }

  /// Files that are real here (opened, created here, or kept).
  final Set<String> kept;

  /// Folders kept here in full, new files included.
  final Set<String> pinned;

  /// Server files this app wrote a placeholder for — a placeholder that is
  /// gone without the file leaving the server was deleted by the person.
  final Set<String> placeholders;

  /// Placeholders deleted here in a burst too big to act on alone (an
  /// accident, a folder moved away): wait for "Apagar no servidor" or
  /// "Restaurar".
  final Set<String> pendingDeletes;

  Map<String, dynamic> toJson() => {
    'kept': (kept.toList()..sort()),
    'pinned': (pinned.toList()..sort()),
    'placeholders': (placeholders.toList()..sort()),
    'pendingDeletes': (pendingDeletes.toList()..sort()),
  };

  bool isPinned(String path) =>
      pinned.any((d) => path == d || path.startsWith('$d/'));

  /// Downloaded here (or on its way): kept itself or under a pinned folder.
  bool isHere(String path) => kept.contains(path) || isPinned(path);
}

/// The escape character of a Syncthing ignore pattern: a backslash, except on
/// Windows, where the backslash is the path separator and Syncthing falls back
/// to "|" on its own (third_party/syncthing/lib/ignore/ignore.go, defaultEscapeChar).
/// Writing the wrong one turns an escaped name into a glob — a file with "["
/// in its name would stop being downloaded, quietly.
String get ignoreEscapeChar => Platform.isWindows ? '|' : r'\';

/// Escapes a literal path so Syncthing matches it as text, not as a pattern.
/// [escapeChar] defaults to this system's; a test passes it to assert both.
String escapeIgnorePath(String path, {String? escapeChar}) {
  final escape = escapeChar ?? ignoreEscapeChar;
  // The escape character itself needs escaping too. On Windows a literal
  // backslash cannot appear in a name (it is the separator), so it is not in
  // the set there.
  final specials = RegExp('[${RegExp.escape(escape)}*?\\[\\]{}]');
  return path.replaceAllMapped(specials, (m) => '$escape${m[0]}');
}

/// The full rule list for a folder in on-demand mode: placeholders never
/// sync, the kept files and pinned folders do, nothing else.
List<String> onDemandIgnorePatterns(
  OnDemandState state, {
  String? escapeChar,
}) => [
  onDemandRulesHeader,
  '*$placeholderSuffix',
  for (final d in state.pinned.toList()..sort())
    '!/${escapeIgnorePath(d, escapeChar: escapeChar)}',
  for (final f in state.kept.toList()..sort())
    '!/${escapeIgnorePath(f, escapeChar: escapeChar)}',
  '*',
];

/// Whether [rules] are the ones this app writes for on-demand mode.
bool isOnDemandRules(List<String> rules) =>
    rules.isNotEmpty && rules.first == onDemandRulesHeader;

/// The placeholder's text: says what it is to whoever opens it in an
/// editor, and records the server file it stands for — so one moved or
/// renamed here can be recognized.
String placeholderContent(String path, GlobalFile file) =>
    'File Browser Sync\n'
    'Este arquivo está só no servidor. Clique duas vezes para baixar e '
    'abrir, ou use o app File Browser Sync.\n'
    'path=${jsonEncode(path)}\n'
    'size=${file.size}\n';

/// The server path a placeholder stands for, or null if [content] is not
/// one of ours.
String? placeholderPath(String content) {
  if (!content.startsWith('File Browser Sync\n')) return null;
  final m = RegExp(r'^path=(.*)$', multiLine: true).firstMatch(content);
  if (m == null) return null;
  try {
    return jsonDecode(m[1]!) as String;
  } catch (_) {
    return null;
  }
}

/// What a folder holds on this computer.
class LocalScan {
  LocalScan({
    required this.hasMarker,
    Set<String>? realFiles,
    Map<String, String?>? placeholders,
    Set<String>? unreadable,
  }) : realFiles = realFiles ?? {},
       placeholders = placeholders ?? {},
       unreadable = unreadable ?? {};

  /// `.stfolder` is there — without it the disk may be gone, and every
  /// placeholder would look deleted.
  final bool hasMarker;

  /// Real files (not placeholders, not Syncthing's own).
  final Set<String> realFiles;

  /// Placeholders found, keyed by the path they sit at (without the
  /// suffix), with the server path written inside (null if unreadable).
  final Map<String, String?> placeholders;

  /// Folders that could not be listed ("Docs/"): what is in them is
  /// unknown, never gone.
  final Set<String> unreadable;

  bool unseen(String path) => unreadable.any(path.startsWith);
}

/// Whether this system can hold a file at [path]. Asked before writing: on
/// Windows "a:b" does not fail, it makes a file "a".
bool canExistHere(String path, {bool? windows}) =>
    !(windows ?? Platform.isWindows) ||
    !path.contains(RegExp(r'[<>:"|?*\\\x00-\x1f]'));

/// Syncthing's own entries, never the person's files.
bool _internal(String name) =>
    name == '.stfolder' ||
    name == '.stignore' ||
    name == '.stversions' ||
    name.startsWith('.syncthing.') ||
    name.startsWith('~syncthing~');

/// Walks [root] (no symlinks followed). [requireMarker] false: a folder
/// not registered with the engine yet (no `.stfolder`).
LocalScan scanLocal(Directory root, {bool requireMarker = true}) {
  if (requireMarker && !Directory('${root.path}/.stfolder').existsSync()) {
    return LocalScan(hasMarker: false);
  }
  if (!root.existsSync()) return LocalScan(hasMarker: false);
  final scan = LocalScan(hasMarker: true);
  void walk(Directory dir, String prefix) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      scan.unreadable.add(prefix);
      return;
    }
    for (final e in entries) {
      final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (_internal(name)) continue;
      final rel = '$prefix$name';
      if (e is Directory) {
        walk(e, '$rel/');
      } else if (e is File) {
        if (name.endsWith(placeholderSuffix)) {
          String? original;
          try {
            if (e.lengthSync() < 4096) {
              original = placeholderPath(e.readAsStringSync());
            }
          } catch (_) {}
          scan.placeholders[rel.substring(
                0,
                rel.length - placeholderSuffix.length,
              )] =
              original;
        } else {
          scan.realFiles.add(rel);
        }
      }
    }
  }

  walk(root, '');
  return scan;
}

/// What one pass has to do (see [planReconcile]).
class ReconcilePlan {
  final Set<String> createPlaceholders = {};
  final Set<String> removePlaceholders = {};
  final Set<String> keep = {};
  final Set<String> forget = {};
  final Set<String> deleteOnServer = {};
  final Map<String, String> moveOnServer = {};
  final Set<String> askToDelete = {};

  bool get isEmpty =>
      createPlaceholders.isEmpty &&
      removePlaceholders.isEmpty &&
      keep.isEmpty &&
      forget.isEmpty &&
      deleteOnServer.isEmpty &&
      moveOnServer.isEmpty &&
      askToDelete.isEmpty;
}

/// Compares the server's files ([global]) with what is here ([scan]):
/// - a file only on the server gets a placeholder;
/// - a real file not in the rules goes into them — opened and downloaded,
///   or created here (it has to go up);
/// - a placeholder the person deleted deletes the file on the server (to
///   its Lixeira) — or, more than [massDeleteThreshold] at once, waits for
///   a confirmation; one moved or renamed moves it there;
/// - what left the server leaves here too.
/// [recentlyGone]: server files this computer just deleted or moved, still
/// in the global index for a few seconds — no placeholder for them.
/// [arriving]: where it just moved them, not in the index yet — their
/// placeholders stay.
/// No `.stfolder` = nothing at all (the disk may be missing).
ReconcilePlan planReconcile({
  required OnDemandState state,
  required Map<String, GlobalFile> global,
  required LocalScan scan,
  Set<String> recentlyGone = const {},
  Set<String> arriving = const {},
  int massDeleteThreshold = 10,
}) {
  final plan = ReconcilePlan();
  if (!scan.hasMarker) return plan;

  final deleted = <String>{};
  for (final path in global.keys) {
    if (recentlyGone.contains(path) || scan.unseen(path)) continue;
    final real = scan.realFiles.contains(path);
    final placeholder = scan.placeholders.containsKey(path);
    if (real) {
      if (!state.isHere(path)) plan.keep.add(path);
      if (placeholder) plan.removePlaceholders.add(path);
    } else if (state.isHere(path) || placeholder) {
      // Downloading (its placeholder stays until it arrives), or deleted
      // here and on its way out of the server.
    } else if (state.placeholders.contains(path)) {
      deleted.add(path);
    } else {
      plan.createPlaceholders.add(path);
    }
  }

  for (final entry in scan.placeholders.entries) {
    final at = entry.key;
    final original = entry.value;
    if (global.containsKey(at) && !recentlyGone.contains(at)) {
      // Moved over another one ("Substituir"): on the server that would mean
      // deleting one of the two files, so both placeholders come back.
      if (original != null && original != at && deleted.remove(original)) {
        plan.createPlaceholders.add(original);
        if (!scan.realFiles.contains(at)) plan.createPlaceholders.add(at);
      }
      continue;
    }
    if (arriving.contains(at)) continue;
    if (original != null && original != at && deleted.remove(original)) {
      plan.moveOnServer[original] = at;
    } else if (state.placeholders.contains(at)) {
      // The file left the server.
      plan.removePlaceholders.add(at);
    }
    // Otherwise a copy the person made: left alone (always ignored).
  }

  for (final path in scan.realFiles) {
    if (!global.containsKey(path) && !state.isHere(path)) plan.keep.add(path);
  }
  for (final path in state.kept) {
    if (!global.containsKey(path) &&
        !scan.realFiles.contains(path) &&
        !scan.unseen(path)) {
      plan.forget.add(path);
    }
  }

  // Already waiting for an answer: keep waiting, never delete alone.
  final waiting = deleted.intersection(state.pendingDeletes);
  final fresh = deleted.difference(state.pendingDeletes);
  if (waiting.isNotEmpty || fresh.length > massDeleteThreshold) {
    plan.askToDelete.addAll(deleted);
  } else {
    plan.deleteOnServer.addAll(fresh);
  }
  return plan;
}
