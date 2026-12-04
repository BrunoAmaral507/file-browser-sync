import 'dart:convert';
import 'dart:io';

import 'file_stat.dart';

/// What one [SyncFolder] (server-side) is paired with on THIS device, plus
/// the last-known contents of each side — the only way a polling pass can
/// tell "new file" apart from "already synced, unchanged". Purely local
/// state: the server has no notion of which device folder a mobile client
/// chose, same as how the desktop app's own Syncthing config is local-only.
/// The [SyncFolderState.localPath] the photo backup used to mark its own
/// entry with, back when the app had a second engine that uploaded the
/// gallery through MediaStore. Only read now, to throw such an entry away
/// (see [SyncStateStore.load]): it is not a folder path, so the folder
/// engine would hunt for a directory by this name and report "pasta local
/// não encontrada" forever.
const legacyPhotoBackupLocalPath = '__media_store_photos__';

class SyncFolderState {
  SyncFolderState({
    required this.localPath,
    Map<String, FileStat>? lastLocal,
    Map<String, FileStat>? lastRemote,
    Set<String>? ignored,
    this.lastSyncAt,
    this.lastSyncFailed = false,
    this.waitingConnection = false,
  }) : lastLocal = lastLocal ?? {},
       lastRemote = lastRemote ?? {},
       ignored = ignored ?? {};

  factory SyncFolderState.fromJson(Map<String, dynamic> json) =>
      SyncFolderState(
        localPath: json['localPath'] as String,
        lastLocal: _mapFromJson(json['lastLocal']),
        lastRemote: _mapFromJson(json['lastRemote']),
        ignored: (json['ignored'] as List?)?.cast<String>().toSet(),
        lastSyncAt: (json['lastSyncAt'] as int?) == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(json['lastSyncAt'] as int),
        lastSyncFailed: json['lastSyncFailed'] as bool? ?? false,
        waitingConnection: json['waitingConnection'] as bool? ?? false,
      );

  final String localPath;

  /// Relative path within the folder -> fingerprint, as last observed.
  final Map<String, FileStat> lastLocal;
  final Map<String, FileStat> lastRemote;

  /// Names in the two maps that "Itens ignorados" was keeping out of sync in
  /// the last pass: what is recorded for them is from before, so it must not
  /// be read as "was here, is gone" when the rule goes away.
  final Set<String> ignored;

  /// When the last sync attempt for this folder (foreground or background)
  /// finished, and whether it failed — without this, the "Ativa" badge in
  /// SyncFoldersScreen only ever meant "not paused", never the actual
  /// outcome of the last attempt. A background sync failing silently for
  /// days (its only trace is `adb logcat`, see background_sync.dart) used
  /// to look identical, badge-wise, to one syncing correctly.
  final DateTime? lastSyncAt;
  final bool lastSyncFailed;

  /// The last attempt found no connection: it says nothing about the folder,
  /// so it is not a failure and [lastSyncAt] stays at the one before.
  final bool waitingConnection;

  Map<String, dynamic> toJson() => {
    'localPath': localPath,
    'lastLocal': lastLocal.map((k, v) => MapEntry(k, v.toJson())),
    'lastRemote': lastRemote.map((k, v) => MapEntry(k, v.toJson())),
    if (ignored.isNotEmpty) 'ignored': ignored.toList(),
    'lastSyncAt': lastSyncAt?.millisecondsSinceEpoch,
    'lastSyncFailed': lastSyncFailed,
    if (waitingConnection) 'waitingConnection': true,
  };

  /// A copy with only the last-attempt fields replaced — the lastLocal and
  /// lastRemote fingerprints carry over unchanged, since a failed attempt
  /// doesn't invalidate whatever progress a partial sync did make.
  SyncFolderState withLastSync({required bool failed}) => SyncFolderState(
    localPath: localPath,
    lastLocal: lastLocal,
    lastRemote: lastRemote,
    ignored: ignored,
    lastSyncAt: DateTime.now(),
    lastSyncFailed: failed,
  );

  SyncFolderState waiting() => SyncFolderState(
    localPath: localPath,
    lastLocal: lastLocal,
    lastRemote: lastRemote,
    ignored: ignored,
    lastSyncAt: lastSyncAt,
    waitingConnection: true,
  );

  static Map<String, FileStat> _mapFromJson(Object? json) =>
      (json as Map?)
          ?.map(
            (k, v) => MapEntry(
              k as String,
              FileStat.fromJson(v as Map<String, dynamic>),
            ),
          )
          .cast<String, FileStat>() ??
      {};
}

/// Persists [SyncFolderState] per server folder ID to a single JSON file —
/// small enough (a handful of folders, each with a flat file list) that one
/// file beats standing up sqlite for this.
class SyncStateStore {
  SyncStateStore(this.filePath);

  final String filePath;

  Future<Map<String, SyncFolderState>> load() async {
    final file = File(filePath);
    if (!file.existsSync()) return {};
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return json.map(
          (id, v) =>
              MapEntry(id, SyncFolderState.fromJson(v as Map<String, dynamic>)),
        )
        // An entry left by the photo backup, which this app no longer
        // has. Its localPath is a sentinel, not a directory, so leaving
        // it in would put a permanently broken folder in Arquivos.
        ..removeWhere((_, s) => s.localPath == legacyPhotoBackupLocalPath);
    } catch (_) {
      // A background isolate killed mid-write (WorkManager is a prime
      // candidate — see CLAUDE.md) can leave this file truncated or
      // otherwise malformed. Treating that as corruption fatal to every
      // future sync (foreground and background alike) would be far worse
      // than just falling back to "no saved state" here: the next sync
      // pass re-derives what changed by comparing against the real
      // filesystem/server contents, the same as an actual first run.
      return {};
    }
  }

  Future<void> save(Map<String, SyncFolderState> states) async {
    final file = File(filePath);
    await file.parent.create(recursive: true);
    final json = states.map((id, s) => MapEntry(id, s.toJson()));
    // Written to a temp file and renamed into place rather than written
    // directly to filePath: a rename is atomic on the same filesystem, so
    // a process killed mid-write (see load's comment above) leaves either
    // the old complete file or the new complete one — never a half-written
    // one — as the file another isolate/process might read concurrently.
    final tmp = File('$filePath.tmp');
    await tmp.writeAsString(jsonEncode(json));
    await tmp.rename(file.path);
  }
}
