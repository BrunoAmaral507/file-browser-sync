import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';

import 'storage_access.dart' show StorageAccessDenied;

import 'file_stat.dart';
import 'sync_marker.dart';
import 'sync_state_store.dart';

/// Result of one [PollingSyncEngine.syncOnce] pass, shown to the user —
/// there is no engine process to ask "is it working?" the way Syncthing's
/// status endpoint answers that for the desktop app, so this return value
/// is the only feedback loop mobile sync has.
class SyncSummary {
  const SyncSummary({
    this.uploaded = 0,
    this.downloaded = 0,
    this.deletedLocally = 0,
    this.deletedRemotely = 0,
    this.conflicts = 0,
    this.failed = 0,
    this.failureReason,
    this.warning,
    this.offline = false,
    this.yielded = false,
  });

  final int uploaded;
  final int downloaded;
  final int deletedLocally;
  final int deletedRemotely;
  final int conflicts;
  final int failed;

  /// Why the first failed file failed, as "nome: motivo". A count alone
  /// cannot tell a dropped connection (retrying will fix it) from a file
  /// that will never go through (the quota is full, the name is refused)
  /// — and the second kind is re-read and re-sent whole on every pass,
  /// every 15 minutes, with nothing on screen to act on.
  final String? failureReason;

  /// Set when the pass refused to run at all — e.g. the empty-folder safety
  /// guard tripped. Everything else stays zero in that case.
  final String? warning;

  /// The connection dropped partway. What was left keeps its records and
  /// waits for the next pass; it did not fail.
  final bool offline;

  /// Stopped (with [offline]'s bookkeeping) because the open app took the
  /// turn; nothing went wrong.
  final bool yielded;
}

/// Thrown from inside a transfer to stop the pass at a safe point.
/// The file being sent was deleted or changed meanwhile: it is not sent,
/// and the next pass sees what became of it.
class FileChangedMidway implements Exception {
  const FileChangedMidway();
}

class PassYielded implements Exception {
  const PassYielded();
}

/// The part of a relinked folder that is demonstrably already in sync.
/// See [PollingSyncEngine.resumeBaseline].
class ResumeBaseline {
  const ResumeBaseline({
    required this.local,
    required this.remote,
    required this.needsCheck,
  });

  /// Always the same key set as [remote] — see the invariant in
  /// [PollingSyncEngine.resumeBaseline].
  final Map<String, FileStat> local;
  final Map<String, FileStat> remote;

  /// How many files were on both sides but could not be vouched for, so
  /// the first pass will look at them.
  final int needsCheck;

  /// How many are resumed untouched.
  int get resumed => local.keys.where((k) => !k.endsWith('/')).length;
}

/// Syncs one [SyncFolder] between a local device folder and its server path
/// by polling — the mobile counterpart to the desktop app's
/// SyncthingLocalEngine, minus the P2P engine (unworkable in Android
/// background limits — see docs/decisoes/, Fase 4). Every pass re-scans
/// both sides and diffs against the last-known fingerprints in
/// [SyncFolderState], since there is no live engine maintaining that state
/// continuously between polls.
///
/// Subfolders sync too: every key in the snapshots is a path relative to
/// the folder ("Viagem/foto.jpg"), so a file inside a subfolder is just
/// another name to the rules below. (Until 2026-11-27 it was flat and a
/// subfolder was skipped with "Subpastas não sincronizam neste celular".)
/// Folders are entries too, keyed with a trailing "/" ("Viagem/") and a
/// fixed [_dirStat], so an empty folder crosses like a file does (the
/// desktop's Syncthing already did). They are handled after the files, in
/// [_syncDirs]. Until 2026-11-29 a folder only appeared with its first
/// file, so a tree of empty folders made on the phone never reached the
/// server.
class PollingSyncEngine {
  PollingSyncEngine(
    this.filesApi, {
    this.hasFullAccess,
    this.serverUrl,
    this.installId,
  });

  /// Tells this install's unfinished uploads from another phone's.
  final Future<String> Function()? installId;

  final FilesApi filesApi;

  /// Which server these folders belong to, written into the marker so a
  /// fresh install can tell "this folder is mine" from "this folder synced
  /// with some other server". Null (tests) simply leaves the line out.
  final String? serverUrl;

  /// Whether the app may see every file of a phone folder ("Acesso a todos
  /// os arquivos"). Without it Android's scoped storage shows only the files
  /// this app created itself — no error — so the others look deleted and a
  /// pass would delete them on the server (seen on the emulator: the
  /// camera's photos went to the Lixeira). Checked before every pass, in
  /// the background too; null (tests, other platforms) = full access.
  final Future<bool> Function()? hasFullAccess;

  Future<SyncSummary> syncOnce({
    required String serverPath,
    required LvSyncMode mode,
    required SyncFolderState state,
    String? folderId,
    IgnoreRules? ignore,
    void Function(String name, bool upload, int done, int total)? onProgress,
    Future<void> Function()? checkpoint,
    // Asked between files and between upload pieces; true ends the pass
    // there, as if the connection had dropped (the next one continues).
    bool Function()? yieldNow,
    // A file finished moving (upload confirmed by the server, download
    // written in full): what the "done" notification lists.
    void Function(String name, bool upload)? onFileDone,
  }) async {
    // LvSyncFolder.path (as returned by the server) never has a leading
    // slash, but every FilesApi/LvApiClient method requires one.
    // "" for the root of a share (FilesApi.shared): names then join as
    // "/name", never "//name".
    final trimmed = serverPath.replaceAll(RegExp(r'^/+|/+$'), '');
    final normalizedPath = trimmed.isEmpty ? '' : '/$trimmed';

    if (hasFullAccess != null && !await hasFullAccess!()) {
      throw StorageAccessDenied(state.localPath);
    }

    final localDir = Directory(state.localPath);
    if (!localDir.existsSync()) {
      return SyncSummary(warning: appStrings.engineFolderMissing);
    }

    // A marker this engine writes itself (mirroring the server/desktop
    // side's own .stfolder) — its whole point is to distinguish "genuinely
    // empty folder" from "a different, unmounted filesystem is being
    // presented at this same path" (e.g. an SD card that came loose): the
    // marker would be missing in the second case since it was never
    // written to whatever IS actually mounted there right now, whereas a
    // real (if empty) folder still has it. There is no equivalent guard
    // needed for the server side here — server/syncthingmgr already
    // owns that protection for the real disk at /mnt (see CLAUDE.md).
    // Renamed from `.levia-sync-marker`: a folder marked before the rename
    // is a real folder, so the old marker still counts — otherwise the
    // first pass after an update would look like the storage was swapped.
    final existing = readSyncMarker(state.localPath);
    if (existing == null) {
      // It synced here before and the marker is gone: another card, or a
      // folder deleted and made again. Nothing is written, not even a new
      // marker — with one, the next pass read "all deleted here" and deleted
      // everything on the server.
      if (state.lastLocal.isNotEmpty || state.lastRemote.isNotEmpty) {
        return SyncSummary(warning: appStrings.engineStorageChanged);
      }
      // Without a marker the guard above could never let a second pass run.
      if (!writeSyncMarker(
        state.localPath,
        folderId: folderId,
        server: serverUrl,
      )) {
        throw StorageAccessDenied(state.localPath);
      }
    } else if (markerNeedsUpgrade(existing, folderId)) {
      // A marker from before they carried anything (including the legacy
      // name). Fill it in so an uninstall from here on is recoverable.
      // Failing is fine: the folder is marked either way, which is all the
      // guard below asks.
      writeSyncMarker(state.localPath, folderId: folderId, server: serverUrl);
    }

    final curLocal = _scanLocal(localDir);
    final Map<String, FileStat> curRemote;
    try {
      curRemote = await _scanRemote(
        normalizedPath.isEmpty ? '/' : normalizedPath,
      );
    } on LvApiException catch (e) {
      if (isConnectionError(e)) rethrow;
      return SyncSummary(warning: appStrings.engineServerReadFailed('$e'));
    }

    var uploaded = 0, downloaded = 0, deletedLocally = 0, deletedRemotely = 0;
    var conflicts = 0, failed = 0;
    String? failureReason;
    final newLastLocal = <String, FileStat>{};
    final newLastRemote = <String, FileStat>{};
    var offline = false, yielded = false;
    final handled = <String>{};

    // Sent, but the server did not say what it has now.
    final unconfirmed = <String>{};

    /// Sends [name] and returns what both sides have now. The server stamps
    /// an upload with the moment it wrote it, so its side has to come from
    /// the server, and right away: read at the end of the pass, an edit
    /// somebody else made meanwhile was recorded as already seen here.
    Future<(FileStat, FileStat)> upload(String name) async {
      final file = File('${state.localPath}/$name');
      final before = file.statSync();
      final here = FileStat(size: before.size, modified: before.modified);
      final writtenAt = await filesApi.uploadFile(
        '$normalizedPath/$name',
        length: before.size,
        key:
            '${await installId?.call() ?? 'x'}-${before.size}-'
            '${before.modified.microsecondsSinceEpoch}',
        // Deleted while being sent: a 2026-12-02 upload went on to the end
        // (the open file stays readable) and then failed the folder. Looked
        // at about once a second, so it stops within one piece.
        open: (start) {
          var lookedAt = DateTime.now();
          return file.openRead(start).map((part) {
            if (yieldNow?.call() ?? false) throw const PassYielded();
            final now = DateTime.now();
            if (now.difference(lookedAt) > const Duration(seconds: 1)) {
              lookedAt = now;
              final s = file.statSync();
              if (s.size != before.size || s.modified != before.modified) {
                throw const FileChangedMidway();
              }
            }
            return part;
          });
        },
        unchanged: () async {
          final now = file.statSync();
          return now.size == before.size && now.modified == before.modified;
        },
        onProgress: (n) => onProgress?.call(name, true, n, before.size),
      );
      onFileDone?.call(name, true);
      if (writtenAt != null) {
        return (here, FileStat(size: before.size, modified: writtenAt));
      }
      try {
        final there = await filesApi.get('$normalizedPath/$name');
        // Another size: somebody wrote over it already, for the next pass.
        if (!there.isDir && there.size == before.size) {
          return (here, FileStat(size: there.size, modified: there.modified));
        }
      } catch (_) {
        // The upload did happen; the next pass looks at the server again.
      }
      unconfirmed.add(name);
      return (here, here);
    }

    Future<File> fetch(
      String name,
      int size, {
      FileStat? replacing,
      bool conflictSuffix = false,
    }) async {
      final file = await _download(
        normalizedPath,
        name,
        state.localPath,
        replacing: replacing,
        conflictSuffix: conflictSuffix,
        onProgress: (n) => onProgress?.call(name, false, n, size),
      );
      onFileDone?.call(name, false);
      return file;
    }

    /// [replacing]: what the scan saw at [name], null for nothing.
    Future<FileStat> download(String name, int size, FileStat? replacing) =>
        fetch(name, size, replacing: replacing).then(_statOf);

    Future<void> deleteHere(String name, FileStat seen) async {
      final file = File('${state.localPath}/$name');
      if (!_isStill(file, seen)) throw const FileChangedMidway();
      await file.delete();
      deletedLocally++;
    }

    // "Itens ignorados": an ignored name takes no part in the pass — nothing
    // is sent, fetched or deleted for it, and what was recorded about it
    // waits untouched.
    final rules = ignore ?? IgnoreRules.none;
    bool ignored(String n) =>
        rules.ignores(_isDir(n) ? n.substring(0, n.length - 1) : n);
    for (final name in state.ignored) {
      if (ignored(name)) continue;
      // No longer ignored. If it left one side meanwhile that was never
      // synced as a deletion: forgetting it makes it new again, so it comes
      // back instead of being deleted on the other side.
      if (curLocal.containsKey(name) && curRemote.containsKey(name)) continue;
      state.lastLocal.remove(name);
      state.lastRemote.remove(name);
    }

    final allNames = <String>{};
    final newIgnored = <String>{};
    final clashes = _caseClashes(
      {...curLocal.keys, ...curRemote.keys}.where((n) => !ignored(n)),
    );
    if (clashes.isNotEmpty) {
      failed += clashes.where((n) => !_isDir(n)).length;
      failureReason = appStrings.engineCaseClash(clashes.take(2).join(', '));
    }
    for (final name in {
      ...curLocal.keys,
      ...curRemote.keys,
      ...state.lastLocal.keys,
      ...state.lastRemote.keys,
    }) {
      // Clashing ones wait the same way, until one of them is renamed.
      if (!ignored(name) && !clashes.contains(name)) {
        allNames.add(name);
        continue;
      }
      final here = state.lastLocal[name], there = state.lastRemote[name];
      if (here != null) newLastLocal[name] = here;
      if (there != null) newLastRemote[name] = there;
      if (here != null || there != null) newIgnored.add(name);
    }
    // Files deleted on the server this pass: a folder the phone deleted is
    // only removed there if nothing else is left in it.
    final deletedRemoteNames = <String>{};
    var savedAt = DateTime.now();

    for (final name in allNames.where((n) => !_isDir(n))) {
      if (yieldNow?.call() ?? false) {
        offline = yielded = true;
        break;
      }
      try {
        final local = curLocal[name];
        final remote = curRemote[name];
        final prevLocal = state.lastLocal[name];
        final prevRemote = state.lastRemote[name];
        final localChanged =
            local != null && !(prevLocal?.matches(local) ?? false);
        final remoteChanged =
            remote != null && !(prevRemote?.matches(remote) ?? false);

        // The mode keeps the server's meaning (same as the web and the
        // desktop's engine): receiveOnly = the server only receives, so
        // this device only uploads; sendOnly = the server only sends, so
        // this device only downloads. This switch used to read them from
        // the phone's side — the same folder did opposite things here and
        // on the desktop.
        switch (mode) {
          case LvSyncMode.receiveOnly:
            if (local != null) {
              var (here, there) = (local, prevRemote ?? local);
              if (localChanged) {
                (here, there) = await upload(name);
                uploaded++;
              }
              newLastLocal[name] = here;
              newLastRemote[name] = there;
            } else if (remote != null) {
              if (prevLocal != null) {
                // Was here before and is gone now: this device deleted it.
                await filesApi.delete('$normalizedPath/$name');
                deletedRemoteNames.add(name);
                deletedRemotely++;
              } else {
                // Never came from this device — someone put it on the
                // server (the web, another device). Not ours to delete;
                // remember it so the next pass says the same thing. Same
                // care the two-way branch below already takes.
                newLastRemote[name] = remote;
              }
            }
            break;

          case LvSyncMode.sendOnly:
            if (remote != null) {
              var here = local;
              if (remoteChanged) {
                // The stat of what was just written, never the server's: a
                // downloaded file carries the moment the download finished.
                here = await download(name, remote.size, local);
                downloaded++;
              }
              // Not here (deleted on this phone) is not recorded as here: once
              // the folder may send, that read as a deletion to pass on.
              if (here != null) newLastLocal[name] = here;
              newLastRemote[name] = remote;
            } else if (local != null) {
              if (prevRemote != null) {
                // Came from the server before and is gone there now:
                // follow the deletion.
                await deleteHere(name, local);
              } else {
                // A file made on this phone, never on the server. There
                // is no Lixeira here — deleting it loses it for good.
                newLastLocal[name] = local;
              }
            }
            break;

          case LvSyncMode.bidirectional:
            if (local != null && remote != null) {
              // Each side's own stat after whatever this pass did to it.
              var (here, there) = (local, remote);
              if (localChanged && remoteChanged && !local.matches(remote)) {
                final copy = await fetch(
                  name,
                  remote.size,
                  conflictSuffix: true,
                );
                if (await _sameContent(
                  copy,
                  File('${state.localPath}/$name'),
                )) {
                  await copy.delete();
                } else {
                  // The server's version stays here as the copy, and this
                  // phone's goes up: left here only, it read as "em dia"
                  // and the server's next change replaced it.
                  try {
                    (here, there) = await upload(name);
                  } catch (_) {
                    // Still on the server: the next pass makes it again,
                    // instead of one more copy per try.
                    await copy.delete();
                    rethrow;
                  }
                  conflicts++;
                }
              } else if (localChanged) {
                (here, there) = await upload(name);
                uploaded++;
              } else if (remoteChanged) {
                here = await download(name, remote.size, local);
                downloaded++;
              }
              newLastLocal[name] = here;
              newLastRemote[name] = there;
            } else if (local != null) {
              if (prevRemote != null && !localChanged) {
                // Was on the server, is gone there, and nobody touched it
                // here since: deleted elsewhere (the web, the computer) —
                // follow it. This branch used to re-upload instead, so in
                // two-way mode a deletion never reached this phone and the
                // file came back to the server on the next pass. The copy
                // that was deleted is in the server's Lixeira.
                await deleteHere(name, local);
              } else {
                // Brand new here, or edited here after the server deleted
                // it: keeping the edit beats silently deleting it.
                final (here, there) = await upload(name);
                uploaded++;
                newLastLocal[name] = here;
                newLastRemote[name] = there;
              }
            } else if (remote != null) {
              if (prevLocal != null && !remoteChanged) {
                // Was here before, deleted locally, remote hasn't moved
                // since — propagate the deletion.
                await filesApi.delete('$normalizedPath/$name');
                deletedRemoteNames.add(name);
                deletedRemotely++;
              } else {
                final here = await download(name, remote.size, null);
                downloaded++;
                newLastLocal[name] = here;
                newLastRemote[name] = remote;
              }
            }
            break;
        }
        handled.add(name);
        // What is done is remembered at once: a pass cut short used to come
        // back to every one of these as changed on both sides.
        final (here, far) = (newLastLocal[name], newLastRemote[name]);
        if ((localChanged || remoteChanged) &&
            here != null &&
            far != null &&
            !unconfirmed.contains(name)) {
          state.lastLocal[name] = here;
          state.lastRemote[name] = far;
          // Each save writes the whole state file: not one per small file.
          final now = DateTime.now();
          if (checkpoint != null &&
              (here.size > FilesApi.uploadChunk ||
                  now.difference(savedAt) > const Duration(seconds: 5))) {
            await checkpoint();
            savedAt = now;
          }
        }
      } on Object catch (e) {
        if (e is PassYielded) {
          offline = yielded = true;
          break;
        }
        if (isConnectionError(e)) {
          offline = true;
          break;
        }
        handled.add(name);
        // The record stays as it was, so the next pass sees the same change
        // again. Forgetting it made a refused upload (quota full) look like
        // a file changed on both sides.
        final here = state.lastLocal[name], there = state.lastRemote[name];
        if (here != null) newLastLocal[name] = here;
        if (there != null) newLastRemote[name] = there;
        // Not a failure: as if this pass had not looked at it.
        if (e is FileChangedMidway) continue;
        failed++;
        // Keep the first reason: the count on its own said nothing, and a
        // file that can never go through would be retried in silence for
        // ever.
        failureReason ??= '$name: $e';
      }
    }

    if (offline) {
      // Nothing is known to have changed for the rest: same records.
      for (final name in allNames) {
        if (handled.contains(name)) continue;
        final here = state.lastLocal[name], there = state.lastRemote[name];
        if (here != null) newLastLocal[name] = here;
        if (there != null) newLastRemote[name] = there;
      }
    } else {
      failureReason = await _syncDirs(
        allNames.where(_isDir),
        mode: mode,
        state: state,
        serverPath: normalizedPath,
        curRemote: curRemote,
        deletedRemoteNames: deletedRemoteNames,
        newLastLocal: newLastLocal,
        newLastRemote: newLastRemote,
        failureReason: failureReason,
        onFailed: () => failed++,
      );
    }

    // Only a pass that actually ran gets here — the early returns above
    // (folder missing, storage swapped, server unreadable) leave the
    // stamp alone, so a run of failures can never make an old baseline
    // look fresh to a later resume.
    if (!offline) {
      writeSyncMarker(
        state.localPath,
        folderId: folderId,
        server: serverUrl,
        lastSyncAt: DateTime.now(),
      );
    }

    state.lastLocal
      ..clear()
      ..addAll(newLastLocal);
    state.lastRemote
      ..clear()
      ..addAll(newLastRemote);
    state.ignored
      ..clear()
      ..addAll(newIgnored);

    return SyncSummary(
      uploaded: uploaded,
      downloaded: downloaded,
      deletedLocally: deletedLocally,
      deletedRemotely: deletedRemotely,
      conflicts: conflicts,
      failed: failed,
      failureReason: failureReason,
      offline: offline,
      yielded: yielded,
    );
  }

  /// A phone that lost its network gets no error, only silence, and a pass
  /// waiting for ever holds every folder behind it.
  static const listingLimit = Duration(seconds: 90);

  static bool _isDir(String name) => name.endsWith('/');

  /// A folder's stat never changes: its mtime moves with every file written
  /// into it, which says nothing about the folder itself.
  static final _dirStat = FileStat(
    size: 0,
    modified: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );

  /// The folder rules, run after the files so a folder is judged as the
  /// file rules left it (a download may have made it, a followed deletion
  /// may have pruned it). Deepest first, so deleting "A/B/" comes before
  /// deciding whether "A/" is empty. The modes mean what they mean for
  /// files, and nothing that still holds something is ever removed.
  /// Returns the first failure reason, keeping one the files already set.
  Future<String?> _syncDirs(
    Iterable<String> dirs, {
    required LvSyncMode mode,
    required SyncFolderState state,
    required String serverPath,
    required Map<String, FileStat> curRemote,
    required Set<String> deletedRemoteNames,
    required Map<String, FileStat> newLastLocal,
    required Map<String, FileStat> newLastRemote,
    required String? failureReason,
    required void Function() onFailed,
  }) async {
    final ordered = dirs.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final name in ordered) {
      final path = name.substring(0, name.length - 1);
      final localDir = Directory('${state.localPath}/$path');
      try {
        final here = localDir.existsSync();
        final there = curRemote.containsKey(name);
        final wasHere = state.lastLocal.containsKey(name);
        final wasThere = state.lastRemote.containsKey(name);
        if (here && there) {
          newLastLocal[name] = _dirStat;
          newLastRemote[name] = _dirStat;
        } else if (here) {
          if (wasThere && mode != LvSyncMode.receiveOnly) {
            // Gone on the server: follow it, but only while empty — what
            // came from there the file rules already removed, so anything
            // left is this phone's own.
            if (localDir.listSync().isEmpty) {
              localDir.deleteSync();
            } else {
              newLastLocal[name] = _dirStat;
            }
          } else if (!wasThere && mode != LvSyncMode.sendOnly) {
            // New here. Creating an existing folder is a no-op on the
            // server (MkdirAll), so one a file upload already made is fine.
            await filesApi.createDirectory('$serverPath/$path');
            newLastLocal[name] = _dirStat;
            newLastRemote[name] = _dirStat;
          } else {
            newLastLocal[name] = _dirStat;
          }
        } else if (there) {
          if (wasHere && mode != LvSyncMode.sendOnly) {
            // Deleted on this phone: removed on the server only if all it
            // held there was deleted too — never a file the phone never saw.
            final left = curRemote.keys.any(
              (k) =>
                  k != name &&
                  k.startsWith(name) &&
                  !deletedRemoteNames.contains(k),
            );
            if (!left) {
              await filesApi.delete('$serverPath/$path');
              deletedRemoteNames.add(name);
            } else {
              newLastRemote[name] = _dirStat;
            }
          } else if (!wasHere && mode != LvSyncMode.receiveOnly) {
            await localDir.create(recursive: true);
            newLastLocal[name] = _dirStat;
            newLastRemote[name] = _dirStat;
          } else {
            newLastRemote[name] = _dirStat;
          }
        }
      } on Object catch (e) {
        // As for files, a failure never forgets: without its record, a
        // folder deleted here would come back as a new one.
        if (state.lastLocal[name] case final stat?) newLastLocal[name] = stat;
        if (state.lastRemote[name] case final stat?) newLastRemote[name] = stat;
        onFailed();
        failureReason ??= '$name: $e';
      }
    }
    return failureReason;
  }

  /// What this phone and the server already agreed on, for a folder being
  /// relinked after the app was reinstalled.
  ///
  /// Without this, relinking writes an EMPTY baseline, and the first pass
  /// then sees every file as changed on both sides at once. In two-way
  /// mode that makes a conflict copy of every single file present on both
  /// sides — not just the divergent ones — and re-uploads the rest, which
  /// also makes the server archive each replaced file into .stversions: a
  /// second full copy of the folder, counted against the quota.
  ///
  /// Why it cannot simply compare the two sides: mtimes are only
  /// comparable WITHIN one side. An upload is stamped with the time the
  /// server wrote it, and a download with the time it finished here, so
  /// two copies of the same file essentially never share an mtime. What IS
  /// comparable is each side against [lastSyncAt] — the end of this
  /// phone's last successful pass, which the folder's marker carries.
  ///
  /// So a name is seeded only when all of this holds: it is on both sides,
  /// the sizes match, and NEITHER side was touched since [lastSyncAt].
  /// Anything else is left out, and the ordinary rules deal with it — a
  /// divergent file becomes one conflict copy, an unmatched one is copied
  /// across. Both honest, nothing lost.
  ///
  /// The invariant that keeps this safe: a name is never written into one
  /// map without the other, and never when it is missing from either side.
  /// `prevLocal != null && local == null` is exactly the signal "this
  /// phone deleted it", so seeding an absent name would invent a deletion
  /// and wipe the server's copy.
  ///
  /// Known limit, inherent to inferring from names and stats: a file
  /// deleted on either side while the app was gone is not seen as deleted
  /// and comes back. The safe direction — the alternative is deleting from
  /// unverifiable state — but the person has to be told.
  Future<ResumeBaseline> resumeBaseline({
    required String serverPath,
    required String localPath,
    required DateTime lastSyncAt,
  }) async {
    // Before anything is inferred: a partial listing (no "Acesso a todos
    // os arquivos") would make real files look server-only and get them
    // all downloaded again.
    if (hasFullAccess != null && !await hasFullAccess!()) {
      throw StorageAccessDenied(localPath);
    }
    final trimmed = serverPath.replaceAll(RegExp(r'^/+|/+$'), '');
    final normalizedPath = trimmed.isEmpty ? '/' : '/$trimmed';

    final local = _scanLocal(Directory(localPath));
    final remote = await _scanRemote(normalizedPath);

    // A file transferred DURING the last pass gets its destination mtime a
    // moment before lastSyncAt is written.
    final cutoff = lastSyncAt.add(const Duration(seconds: 2));
    final seededLocal = <String, FileStat>{};
    final seededRemote = <String, FileStat>{};
    var needsCheck = 0;
    for (final name in local.keys) {
      final l = local[name]!;
      final r = remote[name];
      if (r == null) continue;
      if (l.size != r.size ||
          l.modified.isAfter(cutoff) ||
          r.modified.isAfter(cutoff)) {
        needsCheck++;
        continue;
      }
      seededLocal[name] = l;
      seededRemote[name] = r;
    }
    return ResumeBaseline(
      local: seededLocal,
      remote: seededRemote,
      needsCheck: needsCheck,
    );
  }

  /// A copy or download cut short (the app closed) leaves its hidden
  /// `.fbsync-part` behind; one nobody wrote to for an hour is not being
  /// written any more (2026-12-02).
  static void _dropIfStale(File part) {
    try {
      final age = DateTime.now().difference(part.statSync().modified);
      if (age > const Duration(hours: 1)) part.deleteSync();
    } on FileSystemException {
      // Gone already, or not ours to delete: the next pass tries again.
    }
  }

  /// Every file and folder under [dir], keyed by its path relative to [dir]
  /// with "/" (a folder's key ends in "/").
  /// A subfolder that cannot be listed throws, the same as the top one: a
  /// subtree skipped in silence would read as "all deleted here" and the
  /// pass would delete it on the server.
  Map<String, FileStat> _scanLocal(
    Directory dir, [
    String prefix = '',
    Map<String, FileStat>? into,
  ]) {
    final result = into ?? <String, FileStat>{};
    final List<FileSystemEntity> entries;
    try {
      // Links are not followed: one pointing up the tree would never end.
      entries = dir.listSync(followLinks: false);
    } on FileSystemException catch (e) {
      // EACCES (13) / EPERM (1): Android refusing the folder — no "Acesso a
      // todos os arquivos" (media folders like DCIM/Camera need it).
      final code = e.osError?.errorCode;
      if (e is PathAccessException || code == 13 || code == 1) {
        throw StorageAccessDenied(dir.path);
      }
      rethrow;
    }
    for (final entity in entries) {
      final name = entity.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      // Hidden at any depth: the marker, a download in progress
      // (.x.fbsync-part), and any other app's own dot-folder.
      if (name.startsWith('.')) {
        if (entity is File && name.endsWith('.fbsync-part')) {
          _dropIfStale(entity);
        }
        continue;
      }
      if (entity is Directory) {
        result['$prefix$name/'] = _dirStat;
        _scanLocal(entity, '$prefix$name/', result);
      } else if (entity is File) {
        final stat = entity.statSync();
        result['$prefix$name'] = FileStat(
          size: stat.size,
          modified: stat.modified,
        );
      }
    }
    return result;
  }

  /// Every file under [serverPath], keyed like [_scanLocal]. One listing
  /// per folder; a failed one throws and the pass stops, for the same
  /// reason a local one does.
  Future<Map<String, FileStat>> _scanRemote(
    String serverPath, [
    String prefix = '',
    Map<String, FileStat>? into,
  ]) async {
    final entry = await filesApi.get(serverPath).timeout(listingLimit);
    final result = into ?? <String, FileStat>{};
    final base = serverPath == '/' ? '' : serverPath;
    for (final item in entry.items) {
      // .stfolder/.stversions are the server's own Syncthing marker and
      // archive (see CLAUDE.md) — never something this engine created or
      // should ever touch, upload, or delete. At any depth.
      if (item.name.startsWith('.')) continue;
      // Every name here ends up spliced straight into a local path
      // ('$localPath/$name' in _download/delete below) — a name containing
      // "/" (or literally ".."), whether from a malformed listing or a
      // compromised/misbehaving server, must never be allowed to escape
      // localPath. The backend is trusted today (this app's own
      // authenticated server), but nothing enforces that assumption here
      // otherwise.
      // Checked per segment, so it still holds now that names nest.
      if (item.name.contains('/') || item.name == '..') continue;
      if (item.isDir) {
        result['$prefix${item.name}/'] = _dirStat;
        await _scanRemote('$base/${item.name}', '$prefix${item.name}/', result);
        continue;
      }
      result['$prefix${item.name}'] = FileStat(
        size: item.size,
        modified: item.modified,
      );
    }
    return result;
  }

  /// The names that differ from another one only in upper and lower case
  /// ("Foto.jpg", "foto.jpg"), and all that is inside such a folder. The
  /// server keeps both, the phone's storage has room for one: fetching the
  /// second wrote over the first, which then read as deleted here.
  static Set<String> _caseClashes(Iterable<String> names) {
    List<String> levels(String name) => [
      for (var i = 0; i < name.length; i++)
        if (i == name.length - 1 || name[i + 1] == '/')
          if (name[i] != '/') name.substring(0, i + 1),
    ];
    final spelled = <String, String>{};
    final twice = <String>{};
    for (final level in names.expand(levels)) {
      final key = level.toLowerCase();
      if (spelled.putIfAbsent(key, () => level) != level) twice.add(key);
    }
    if (twice.isEmpty) return const {};
    return {
      for (final name in names)
        if (levels(name).any((l) => twice.contains(l.toLowerCase()))) name,
    };
  }

  static FileStat _statOf(File file) {
    final s = file.statSync();
    return FileStat(size: s.size, modified: s.modified);
  }

  /// Whether [file] is as the scan [seen] it (null: nothing there). Asked
  /// right before replacing or deleting it: a pass can take an hour, and
  /// what was saved meanwhile exists nowhere else.
  static bool _isStill(File file, FileStat? seen) {
    final now = file.statSync();
    if (now.type == FileSystemEntityType.notFound) return seen == null;
    // A folder in the way: the write fails on its own, and says so.
    if (now.type == FileSystemEntityType.directory) return true;
    return seen != null &&
        now.size == seen.size &&
        now.modified == seen.modified;
  }

  static Future<bool> _sameContent(File a, File b) async {
    if (a.lengthSync() != b.lengthSync()) return false;
    final one = await a.open(), two = await b.open();
    try {
      for (;;) {
        final x = await one.read(1 << 18), y = await two.read(1 << 18);
        if (!listEquals(x, y)) return false;
        if (x.isEmpty) return true;
      }
    } finally {
      await one.close();
      await two.close();
    }
  }

  /// Returns the file it wrote; its own stat — which is what the local
  /// baseline has to be. A download stamps the file with the moment it
  /// finished, never with the server's timestamp, so recording the server's
  /// value (what this used to do) made the next pass read "changed here" and
  /// send the identical bytes back; on the server that is an overwrite, so
  /// every downloaded file also archived a version against the person's
  /// quota. FileStat.matches compares to the second, which is why it only
  /// showed up when the download did not land inside the same second.
  ///
  /// Streamed, like the uploads: a folder the user picks is routinely the
  /// camera roll, and holding a video in memory runs the app out of heap.
  Future<File> _download(
    String serverPath,
    String name,
    String localPath, {
    FileStat? replacing,
    bool conflictSuffix = false,
    void Function(int done)? onProgress,
  }) async {
    var done = 0;
    // A phone that lost its network gets no error, only silence.
    final body = (await filesApi.rawStream('$serverPath/$name'))
        .timeout(const Duration(seconds: 90))
        .map((part) {
          onProgress?.call(done += part.length);
          return part;
        });
    // [name] may be "Viagem/foto.jpg": the folder is made here (it may be
    // new), and the suffix and the temporary name go on the file's own
    // name, never on the path.
    final slash = name.lastIndexOf('/');
    final dir = slash < 0 ? '' : name.substring(0, slash + 1);
    final fileName = name.substring(slash + 1);
    if (dir.isNotEmpty) {
      await Directory('$localPath/$dir').create(recursive: true);
    }
    final targetName =
        dir + (conflictSuffix ? _withConflictSuffix(fileName) : fileName);
    // Into a temporary name first: a download cut halfway must not leave
    // a truncated file under the real name, which the next pass would
    // then upload back over the good copy on the server.
    final partial = File('$localPath/$dir.$fileName.fbsync-part');
    final sink = partial.openWrite();
    try {
      await sink.addStream(body);
      await sink.close();
    } catch (_) {
      await sink.close().catchError((_) {});
      if (partial.existsSync()) await partial.delete();
      rethrow;
    }
    final target = File('$localPath/$targetName');
    if (!_isStill(target, replacing)) {
      await partial.delete();
      throw const FileChangedMidway();
    }
    return partial.rename(target.path);
  }

  /// "nota (conflito 20261030-143012).txt" — the same date-and-time stamp
  /// the server and the desktop use for a version (versionTimeFormat).
  /// The date alone meant a second conflict for the same file that day
  /// overwrote the first copy — losing exactly what the conflict handling
  /// exists to save. Not translated: it is a name on disk, not screen text.
  String _withConflictSuffix(String name) {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${t.year}${two(t.month)}${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return '$name (conflito $stamp)';
    return '${name.substring(0, dot)} (conflito $stamp)${name.substring(dot)}';
  }
}
