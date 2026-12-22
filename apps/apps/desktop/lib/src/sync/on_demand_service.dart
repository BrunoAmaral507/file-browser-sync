import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_sync_engine/lv_sync_engine.dart';

import 'on_demand.dart';
import '../l10n/l10n.dart';

/// Thrown when freeing space would lose something: the file here is newer
/// than the server's, or the server does not have it yet.
class NotOnServerYet implements Exception {
  NotOnServerYet(this.paths);
  final List<String> paths;
}

/// Runs "Só baixar o que eu abrir" for this computer's folders (see
/// on_demand.dart): one pass per folder every 10 s and after the local
/// engine's index events — Dart cannot watch subfolders on Linux, so new
/// local files are found by the pass. Every change goes through one queue,
/// so a pass and a click never interleave. Lives with the sync engine (also
/// with the window closed). [revision] ticks after anything changes, for
/// the screens to re-read.
class OnDemandService {
  OnDemandService({
    required this.engine,
    required this.stateDir,
    required this.serverFolders,
    required this.serverDeviceId,
  });

  final SyncthingLocalEngine engine;

  /// Where each folder's [OnDemandState] is kept (one JSON per folder).
  final String stateDir;

  /// stFolderId → how to reach the folder's files on the server: the
  /// files API (the user's own, or through a share for a folder someone
  /// shared with them) and the folder's path there.
  final Future<Map<String, ({FilesApi files, String path})>> Function()
  serverFolders;
  final String serverDeviceId;

  final ValueNotifier<int> revision = ValueNotifier(0);

  final Map<String, OnDemandState> _states = {};
  final Map<String, List<String>> _writtenRules = {};
  final Map<String, DateTime> _recentlyGone = {};
  final Map<String, DateTime> _arriving = {};
  Future<void> _queue = Future.value();
  Timer? _timer;
  StreamSubscription<Map<String, dynamic>>? _events;
  Timer? _eventDebounce;
  final Set<String> _eventFolders = {};

  File _stateFile(String folderId) => File('$stateDir/$folderId.json');

  /// Folders in on-demand mode on this computer.
  bool isOnDemand(String folderId) =>
      _states.containsKey(folderId) || _stateFile(folderId).existsSync();

  OnDemandState? stateOf(String folderId) {
    if (_states.containsKey(folderId)) return _states[folderId];
    final file = _stateFile(folderId);
    if (!file.existsSync()) return null;
    try {
      return _states[folderId] = OnDemandState.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } catch (_) {
      return _states[folderId] = OnDemandState();
    }
  }

  void _save(String folderId, OnDemandState state) {
    _states[folderId] = state;
    final file = _stateFile(folderId);
    file.parent.createSync(recursive: true);
    // Write-then-rename: a crash mid-write never leaves half a file.
    final tmp = File('${file.path}.tmp')
      ..writeAsStringSync(jsonEncode(state.toJson()));
    tmp.renameSync(file.path);
  }

  Future<T> _serial<T>(Future<T> Function() task) {
    final result = _queue.then((_) => task());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  void start() {
    _timer ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => reconcileAll(),
    );
    _events ??= engine
        .events(
          types: const [
            'RemoteIndexUpdated',
            'LocalIndexUpdated',
            'ItemFinished',
          ],
        )
        .listen((e) {
          final folder = (e['data'] as Map?)?['folder'] as String?;
          if (folder == null || !isOnDemand(folder)) return;
          _eventFolders.add(folder);
          _eventDebounce?.cancel();
          _eventDebounce = Timer(const Duration(seconds: 1), () {
            final ids = _eventFolders.toList();
            _eventFolders.clear();
            for (final id in ids) {
              reconcile(id);
            }
          });
        });
    reconcileAll();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _eventDebounce?.cancel();
    // Not awaited: the engine's event stream only notices a cancel at its
    // next event, which may never come — it ends when the engine stops.
    unawaited(_events?.cancel());
    _timer = null;
    _events = null;
    // Lets a pass already running finish before the engine goes away.
    await _queue;
  }

  Future<void> reconcileAll() async {
    final Map<String, String> roots;
    try {
      roots = await engine.folderPaths();
    } catch (_) {
      return;
    }
    for (final id in roots.keys.where(isOnDemand)) {
      await reconcile(id);
    }
  }

  Future<String?> _root(String folderId) async =>
      (await engine.folderPaths())[folderId];

  Future<void> _writeRules(String folderId, OnDemandState state) async {
    final rules = onDemandIgnorePatterns(state);
    if (listEquals(_writtenRules[folderId], rules)) return;
    await engine.setLocalIgnores(folderId, rules);
    _writtenRules[folderId] = rules;
  }

  /// Entries of [marks] younger than 2 min (the server's index catches up
  /// in seconds; the margin covers a slow link).
  Set<String> _fresh(Map<String, DateTime> marks) {
    final now = DateTime.now();
    marks.removeWhere((_, t) => now.difference(t).inMinutes >= 2);
    return marks.keys.toSet();
  }

  String _serverPath(String folderPath, String rel) =>
      '/$folderPath/$rel'.replaceAll(RegExp('/+'), '/');

  /// Off the interface's thread: it opens every placeholder of the folder,
  /// every 10 s.
  static Future<LocalScan> _scan(String root) =>
      Isolate.run(() => scanLocal(Directory(root)));

  /// One pass over [folderId] (see planReconcile).
  Future<void> reconcile(String folderId) => _serial(() async {
    final state = stateOf(folderId);
    if (state == null) return;
    final root = await _root(folderId);
    if (root == null) return;
    final Map<String, GlobalFile> global;
    try {
      global = await engine.globalFiles(folderId)
        ..removeWhere((path, _) => !canExistHere(path));
    } catch (_) {
      return;
    }
    // Rules first: a folder created or switched a moment ago must ignore
    // before anything else happens.
    await _writeRules(folderId, state);
    final scan = await _scan(root);
    final plan = planReconcile(
      state: state,
      global: global,
      scan: scan,
      recentlyGone: _fresh(_recentlyGone),
      arriving: _fresh(_arriving),
    );
    if (plan.isEmpty &&
        state.pendingDeletes.isEmpty &&
        state.placeholders.every(
          (p) => scan.placeholders.containsKey(p) || scan.unseen(p),
        ) &&
        scan.placeholders.keys.every(
          (p) => state.placeholders.contains(p) || !global.containsKey(p),
        )) {
      return;
    }

    for (final path in plan.createPlaceholders) {
      _writePlaceholder(root, path, global[path]!);
    }
    for (final path in plan.removePlaceholders) {
      _deletePlaceholder(root, path);
    }
    state.kept
      ..addAll(plan.keep)
      ..removeAll(plan.forget);

    if (plan.deleteOnServer.isNotEmpty || plan.moveOnServer.isNotEmpty) {
      final server = (await serverFolders())[folderId];
      if (server != null) {
        final files = server.files, folderPath = server.path;
        for (final path in plan.deleteOnServer) {
          try {
            await files.delete(_serverPath(folderPath, path));
            _recentlyGone[path] = DateTime.now();
          } on LvApiException catch (e) {
            // Already gone there: nothing to do. Anything else: the next
            // pass tries again (it is still a missing placeholder).
            if (e.statusCode == 404) _recentlyGone[path] = DateTime.now();
          } catch (_) {}
        }
        for (final move in plan.moveOnServer.entries) {
          try {
            await files.rename(
              _serverPath(folderPath, move.key),
              _serverPath(folderPath, move.value),
            );
            _recentlyGone[move.key] = DateTime.now();
            _arriving[move.value] = DateTime.now();
          } catch (_) {
            // Could not move (name taken, offline): put it back where it
            // was, rather than deleting it on the server next pass.
            _renamePlaceholder(root, move.value, move.key);
          }
        }
      }
    }

    state.pendingDeletes
      ..clear()
      ..addAll(plan.askToDelete);
    // What has a placeholder here now, for "was it deleted?" next time.
    // Only what was seen on the disk: one that could not be written (a name
    // too long, a full disk) and was recorded all the same read as deleted
    // by the person 10 s later, and went from the server.
    final written = plan.createPlaceholders.isEmpty ? scan : await _scan(root);
    final unseen = state.placeholders.where(scan.unseen).toSet();
    state.placeholders
      ..clear()
      ..addAll({
        ...unseen,
        for (final p in scan.placeholders.keys)
          if ((global.containsKey(p) || _arriving.containsKey(p)) &&
              !plan.removePlaceholders.contains(p) &&
              !_recentlyGone.containsKey(p))
            p,
        ...plan.createPlaceholders.where(written.placeholders.containsKey),
        ...plan.moveOnServer.values,
        ...plan.askToDelete,
      });
    _save(folderId, state);
    await _writeRules(folderId, state);
    revision.value++;
  });

  void _writePlaceholder(String root, String path, GlobalFile file) {
    try {
      final f = File('$root/$path$placeholderSuffix');
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(placeholderContent(path, file));
      // The server file's date, so sorting by date still means something.
      f.setLastModifiedSync(file.modified);
    } catch (_) {
      // Next pass tries again.
    }
  }

  void _deletePlaceholder(String root, String path) {
    final f = File('$root/$path$placeholderSuffix');
    try {
      // Only ours: never delete a real file that happens to end in .fbsync.
      if (f.existsSync() &&
          f.lengthSync() < 4096 &&
          placeholderPath(f.readAsStringSync()) != null) {
        f.deleteSync();
      }
    } catch (_) {}
  }

  void _renamePlaceholder(String root, String from, String to) {
    try {
      File('$root/$from$placeholderSuffix')
          .renameSync('$root/$to$placeholderSuffix');
    } catch (_) {}
  }

  /// Turns "Só baixar o que eu abrir" on for a folder already here: what is
  /// here stays (kept), nothing is downloaded from now on unless opened.
  /// Subfolders left out by "Não baixar neste computador" become
  /// placeholders.
  Future<void> enable(String folderId) => _serial(() async {
    final root = await _root(folderId);
    if (root == null) throw StateError(appStrings.onDemandFolderNotHere);
    final scan = scanLocal(Directory(root));
    final state = OnDemandState(kept: scan.realFiles);
    _save(folderId, state);
    await _writeRules(folderId, state);
    revision.value++;
  }).then((_) => reconcile(folderId));

  /// Writes the rules for a folder that does not exist in the local engine
  /// yet, straight into its `.stignore` — so nothing is downloaded before
  /// the first pass. Files already in [localPath] stay and go up.
  void prepareNewFolder(String folderId, String localPath) {
    final dir = Directory(localPath);
    final state = OnDemandState(
      kept: scanLocal(dir, requireMarker: false).realFiles,
    );
    dir.createSync(recursive: true);
    File('$localPath/.stignore')
        .writeAsStringSync('${onDemandIgnorePatterns(state).join('\n')}\n');
    _save(folderId, state);
  }

  /// Before taking the placeholders out: stopped halfway (a crash, the
  /// engine down), the next pass would read them as deleted by the person.
  void _expectNoPlaceholders(String folderId, OnDemandState state) {
    state.placeholders.clear();
    state.pendingDeletes.clear();
    _save(folderId, state);
  }

  /// Back to "Baixar tudo": placeholders go, the rules are cleared, and the
  /// local engine downloads the rest.
  Future<void> disable(String folderId) => _serial(() async {
    final state = stateOf(folderId);
    final root = await _root(folderId);
    if (state != null && root != null) {
      final scan = scanLocal(Directory(root));
      _expectNoPlaceholders(folderId, state);
      // Placeholders out BEFORE the rules stop ignoring them, or they
      // would go up as files.
      for (final p in scan.placeholders.keys) {
        _deletePlaceholder(root, p);
      }
    }
    await engine.setLocalIgnores(folderId, const []);
    _writtenRules.remove(folderId);
    _states.remove(folderId);
    final f = _stateFile(folderId);
    if (f.existsSync()) f.deleteSync();
    revision.value++;
  });

  /// The folder stops syncing here ("Remover sincronização"): placeholders
  /// and the generated rules go (they mean nothing without it), what was
  /// downloaded stays. Before the engine forgets the folder's path.
  Future<void> forget(String folderId) => _serial(() async {
    if (!isOnDemand(folderId)) return;
    final root = await _root(folderId);
    if (root != null) {
      _expectNoPlaceholders(folderId, stateOf(folderId)!);
      for (final p in scanLocal(Directory(root)).placeholders.keys) {
        _deletePlaceholder(root, p);
      }
      final rules = File('$root/.stignore');
      try {
        if (rules.existsSync() &&
            rules.readAsStringSync().startsWith(onDemandRulesHeader)) {
          rules.deleteSync();
        }
      } catch (_) {}
    }
    _writtenRules.remove(folderId);
    _states.remove(folderId);
    final f = _stateFile(folderId);
    if (f.existsSync()) f.deleteSync();
    revision.value++;
  });

  /// "Baixar neste computador" for one file.
  Future<void> download(String folderId, String path) => _serial(() async {
    final state = stateOf(folderId);
    if (state == null) return;
    state.kept.add(path);
    _save(folderId, state);
    await _writeRules(folderId, state);
    revision.value++;
  });

  /// "Manter sempre neste computador" (or not) for a folder: everything
  /// under it is downloaded, new files too. Turning it off keeps what is
  /// here; "Liberar espaço" is what removes it.
  Future<void> setPinned(String folderId, String dir, bool pinned) =>
      _serial(() async {
        final state = stateOf(folderId);
        if (state == null) return;
        if (pinned) {
          state.pinned
            ..removeWhere((d) => d.startsWith('$dir/'))
            ..add(dir);
        } else {
          state.pinned.remove(dir);
          final root = await _root(folderId);
          if (root != null) {
            for (final f in scanLocal(Directory(root)).realFiles) {
              if (f.startsWith('$dir/')) state.kept.add(f);
            }
          }
        }
        _save(folderId, state);
        await _writeRules(folderId, state);
        revision.value++;
      });

  /// "Liberar espaço": every file at or under [path] goes back to being a
  /// placeholder — only the ones whose copy here is already on the server
  /// as it is (Syncthing's own record); the others stay and are thrown as
  /// [NotOnServerYet]. Returns the bytes freed.
  Future<int> freeSpace(String folderId, String path) => _serial(() async {
    final state = stateOf(folderId);
    final root = await _root(folderId);
    if (state == null || root == null) return 0;
    state.pinned.removeWhere((d) => d == path || d.startsWith('$path/'));
    final global = await engine.globalFiles(folderId);
    final scan = scanLocal(Directory(root));
    final targets = scan.realFiles
        .where((f) => f == path || f.startsWith('$path/'))
        .toList();
    final safe = <String>[];
    final unsafe = <String>[];
    for (final f in targets) {
      if (global.containsKey(f) &&
          await engine.isSafelyOnServer(
            folderId,
            f,
            serverDeviceId: serverDeviceId,
          )) {
        safe.add(f);
      } else {
        unsafe.add(f);
        // Still has to stay in the rules, or it would never go up.
        state.kept.add(f);
      }
    }
    // Out of the rules first, then wait until the engine ignores them:
    // only then deleting here is not a deletion on the server.
    state.kept.removeAll(safe);
    _save(folderId, state);
    await _writeRules(folderId, state);
    for (final f in safe) {
      if (!await _ignoredHere(folderId, f)) {
        state.kept.add(f);
        unsafe.add(f);
      }
    }
    var freed = 0;
    for (final f in safe.toSet().difference(unsafe.toSet())) {
      final file = File('$root/$f');
      try {
        // Saved in the seconds since the check above: only here.
        if (!sameAsIndexed(file, global[f]!)) {
          state.kept.add(f);
          unsafe.add(f);
          continue;
        }
        freed += file.lengthSync();
        file.deleteSync();
        // Recorded by the next pass, once it sees it there.
        _writePlaceholder(root, f, global[f]!);
        state.placeholders.remove(f);
      } catch (_) {
        state.kept.add(f);
      }
    }
    _save(folderId, state);
    await _writeRules(folderId, state);
    revision.value++;
    if (unsafe.isNotEmpty) throw NotOnServerYet(unsafe);
    return freed;
  });

  /// Whether [file] is still the version the index knows. Two seconds of
  /// slack: that is as fine as FAT keeps a date.
  @visibleForTesting
  static bool sameAsIndexed(File file, GlobalFile indexed) {
    final now = file.statSync();
    return now.size == indexed.size &&
        now.modified.difference(indexed.modified).abs() <=
            const Duration(seconds: 2);
  }

  Future<bool> _ignoredHere(String folderId, String path) async {
    for (var i = 0; i < 20; i++) {
      try {
        if (await engine.isIgnoredHere(folderId, path)) return true;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return false;
  }

  /// "Apagar no servidor" for placeholders deleted in a burst.
  Future<void> confirmDeletes(String folderId) => _serial(() async {
    final state = stateOf(folderId);
    final server = (await serverFolders())[folderId];
    if (state == null || server == null) return;
    final files = server.files, folderPath = server.path;
    for (final path in state.pendingDeletes.toList()) {
      try {
        await files.delete(_serverPath(folderPath, path));
      } on LvApiException catch (e) {
        if (e.statusCode != 404) continue;
      } catch (_) {
        continue;
      }
      _recentlyGone[path] = DateTime.now();
      state.pendingDeletes.remove(path);
      state.placeholders.remove(path);
    }
    _save(folderId, state);
    revision.value++;
  });

  /// "Restaurar": the deleted placeholders come back; nothing changes on
  /// the server.
  Future<void> restoreDeleted(String folderId) => _serial(() async {
    final state = stateOf(folderId);
    final root = await _root(folderId);
    if (state == null || root == null) return;
    final global = await engine.globalFiles(folderId);
    for (final path in state.pendingDeletes) {
      final file = global[path];
      if (file != null) _writePlaceholder(root, path, file);
      // Recorded again by the next pass, once it sees it there.
      state.placeholders.remove(path);
    }
    state.pendingDeletes.clear();
    _save(folderId, state);
    revision.value++;
  });

  static String _withoutTrailingSlash(String path) =>
      path.endsWith('/') ? path.substring(0, path.length - 1) : path;

  /// Windows file names are case-insensitive; everywhere else they are not.
  static bool _startsWithPath(String path, String prefix) => Platform.isWindows
      ? path.toLowerCase().startsWith(prefix.toLowerCase())
      : path.startsWith(prefix);

  /// A placeholder opened from the file manager ([absolutePath] ends in
  /// .fbsync): downloads the real file, waits for it and returns its path
  /// — or null when it is not one of this computer's folders. [onWaiting]
  /// runs once if it is not here within 2 s (big file, slow link).
  Future<String?> openPlaceholder(
    String absolutePath, {
    void Function(String name, int size)? onWaiting,
    Duration timeout = const Duration(minutes: 30),
  }) async {
    if (!absolutePath.endsWith(placeholderSuffix)) return null;
    final realPath = absolutePath.substring(
      0,
      absolutePath.length - placeholderSuffix.length,
    );
    final roots = await engine.folderPaths();
    // The shell hands over "C:\...\x.fbsync" while the engine spells the root
    // its own way, and NTFS ignores case. Compared as they come, nothing
    // would match and the double-click would quietly do nothing.
    final realSlashed = realPath.replaceAll('\\', '/');
    String? folderId;
    var root = '';
    for (final candidate in roots.entries) {
      if (!isOnDemand(candidate.key)) continue;
      final candidateRoot = _withoutTrailingSlash(
        candidate.value.replaceAll('\\', '/'),
      );
      if (!_startsWithPath(realSlashed, '$candidateRoot/')) continue;
      folderId = candidate.key;
      root = candidateRoot;
      break;
    }
    if (folderId == null) return null;
    // The engine always speaks "/" paths, whatever the system's separator is.
    final rel = realSlashed.substring(root.length + 1);
    if (!File(realPath).existsSync()) {
      final global = await engine.globalFiles(folderId);
      if (!global.containsKey(rel)) {
        throw StateError(
          appStrings.onDemandGoneFromServer(rel.split('/').last),
        );
      }
      await download(folderId, rel);
      final started = DateTime.now();
      var told = false;
      while (!File(realPath).existsSync()) {
        final waited = DateTime.now().difference(started);
        if (waited > timeout) {
          throw TimeoutException(appStrings.onDemandTimeout, timeout);
        }
        if (!told && waited.inSeconds >= 2) {
          told = true;
          onWaiting?.call(rel.split('/').last, global[rel]!.size);
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    await reconcile(folderId);
    return realPath;
  }
}
