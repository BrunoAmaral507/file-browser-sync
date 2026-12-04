/// The marker this app leaves inside a synced phone folder.
///
/// It is the ONLY thing about a sync that survives the app being
/// uninstalled: `sync_state.json`, which holds the "server folder ↔ phone
/// folder" link, lives in the app-private directory and Android deletes it
/// with the app. The marker lives in the user's own folder on shared
/// storage, so it is still there afterwards — which is what lets a fresh
/// install work out that a folder used to sync here instead of presenting
/// it as somebody else's.
///
/// It started as a zero-byte file whose mere existence told "genuinely
/// empty folder" apart from "a different filesystem is mounted at this
/// path" (see PollingSyncEngine). That guard still works exactly the same
/// way — it only ever tests existence — and every marker written before
/// this file existed keeps satisfying it.
///
/// Format is `key: value` lines, like Syncthing's own
/// `.stfolder/syncthing-folder-<hash>.txt`, not JSON: a person may well
/// open this in a file manager, and a truncated line file still parses
/// where truncated JSON does not.
library;

import 'dart:io';

/// Written by every version of the app. Never written any more — only read
/// — so an install from before the 2026-10-27 rename keeps counting as
/// marked instead of looking like swapped storage on its first pass.
const legacyMarkerName = '.levia-sync-marker';

/// The marker this app writes.
const markerName = '.fbsync-sync-marker';

/// What a folder's marker says. [existed] is the one field that is always
/// trustworthy; everything else is null for a marker written before the
/// file carried any content, or for one we could not parse.
class SyncMarker {
  const SyncMarker({
    this.folderId,
    this.server,
    this.markedAt,
    this.lastSyncAt,
    this.existed = false,
  });

  /// `LvSyncFolder.id` — which folder of the account this phone folder is.
  final String? folderId;

  /// The server it belongs to. Folder ids are only unique per server, so
  /// resuming requires this to match too.
  final String? server;

  final DateTime? markedAt;

  /// End of the last pass that actually ran. The anchor for deciding what
  /// was already in sync when a reinstall comes back to this folder: mtimes
  /// can only be compared WITHIN one side (the server stamps an upload with
  /// its own write time, and a download is stamped with the time it
  /// finished), so "untouched since this" is the only usable signal.
  final DateTime? lastSyncAt;

  /// A marker file was there — under either name.
  final bool existed;

  /// Whether this marker names [folderId] on [server]. Both have to match:
  /// the same id on another server is a different folder.
  bool identifies(String id, String? serverUrl) =>
      folderId == id && (serverUrl == null || server == serverUrl);
}

/// The marker file to test for existence: the legacy one when it is there,
/// otherwise the current one. Does not create anything.
File resolveMarkerFile(String localPath) {
  final legacy = File('$localPath/$legacyMarkerName');
  return legacy.existsSync() ? legacy : File('$localPath/$markerName');
}

/// Reads whichever marker the folder has. Returns null when it has none.
///
/// Never throws: an unreadable or nonsense marker is reported as present
/// but unidentified, which is exactly how the app behaved before markers
/// carried anything.
SyncMarker? readSyncMarker(String localPath) {
  final current = File('$localPath/$markerName');
  final legacy = File('$localPath/$legacyMarkerName');
  final file = current.existsSync()
      ? current
      : (legacy.existsSync() ? legacy : null);
  if (file == null) return null;

  String text;
  try {
    text = file.readAsStringSync();
  } catch (_) {
    return const SyncMarker(existed: true);
  }
  return parseSyncMarker(text);
}

/// The parser, split out so it can be tested without touching a disk.
SyncMarker parseSyncMarker(String text) {
  String? folderId, server;
  DateTime? markedAt, lastSyncAt;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    // Blank lines, comments, and the keys a future version may add: a
    // marker must never fail to parse, it can only fail to identify.
    if (line.isEmpty || line.startsWith('#')) continue;
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    final key = line.substring(0, colon).trim();
    final value = line.substring(colon + 1).trim();
    if (value.isEmpty) continue;
    switch (key) {
      case 'folderID':
        folderId = value;
      case 'server':
        server = value;
      case 'markedAt':
        markedAt = DateTime.tryParse(value);
      case 'lastSyncAt':
        lastSyncAt = DateTime.tryParse(value);
    }
  }
  return SyncMarker(
    folderId: folderId,
    server: server,
    markedAt: markedAt,
    lastSyncAt: lastSyncAt,
    existed: true,
  );
}

String _format(SyncMarker m) {
  final out = StringBuffer()
    // No accents: this file is read back and compared, and a file manager
    // on another platform may not agree about the encoding.
    ..writeln('# File Browser Sync - nao apague este arquivo.')
    ..writeln('# Ele diz a qual pasta da sua conta esta pasta do celular')
    ..writeln('# corresponde, para o app reencontra-la se for reinstalado.');
  if (m.folderId != null) out.writeln('folderID: ${m.folderId}');
  if (m.server != null) out.writeln('server: ${m.server}');
  if (m.markedAt != null) {
    out.writeln('markedAt: ${m.markedAt!.toUtc().toIso8601String()}');
  }
  if (m.lastSyncAt != null) {
    out.writeln('lastSyncAt: ${m.lastSyncAt!.toUtc().toIso8601String()}');
  }
  return out.toString();
}

/// Creates or updates the folder's marker. Returns false when nothing could
/// be written — the caller decides what that means (for the first write
/// PollingSyncEngine keeps its "unwritable" guard armed; for an update it
/// is simply ignored).
///
/// Three rules worth knowing:
/// - It always writes [markerName], never the legacy name, and leaves a
///   legacy file alone beside it.
/// - **It refuses to overwrite a marker that names a different folder.**
///   First writer wins; a folder shared with two syncs is a mistake to warn
///   about at link time, not to paper over by flipping this file on every
///   pass.
/// - [markedAt] from an existing marker is kept, so "since when" survives
///   an upgrade.
bool writeSyncMarker(
  String localPath, {
  String? folderId,
  String? server,
  DateTime? lastSyncAt,
}) {
  final existing = readSyncMarker(localPath);
  if (existing?.folderId != null &&
      folderId != null &&
      existing!.folderId != folderId) {
    return false;
  }
  final merged = SyncMarker(
    folderId: folderId ?? existing?.folderId,
    server: server ?? existing?.server,
    markedAt: existing?.markedAt ?? DateTime.now(),
    lastSyncAt: lastSyncAt ?? existing?.lastSyncAt,
    existed: true,
  );
  try {
    File('$localPath/$markerName').writeAsStringSync(_format(merged));
    return true;
  } on FileSystemException {
    // A media folder without "Acesso a todos os arquivos": the gallery
    // permission lists photos but refuses a non-media file like this one.
    return false;
  }
}

/// Whether [m] is worth rewriting to carry [folderId]: a marker from before
/// markers had contents, or one that never learned the id.
bool markerNeedsUpgrade(SyncMarker? m, String? folderId) =>
    folderId != null && m != null && m.folderId == null;
