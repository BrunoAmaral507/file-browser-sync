import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter/foundation.dart';

/// What a folder is doing right now: waiting its turn, looking for changes
/// ([file] null) or moving one file.
@immutable
class FolderActivity {
  const FolderActivity({
    this.queued = false,
    this.file,
    this.upload = true,
    this.done = 0,
    this.total = 0,
    this.speed = 0,
    this.copying = false,
  });

  final bool queued;

  /// Files being copied into the folder on this phone, before any pass.
  final bool copying;
  final String? file;
  final bool upload;
  final int done;
  final int total;

  /// Bytes per second; 0 while not known yet.
  final int speed;
}

/// The folders of this phone that are syncing, whichever isolate does it.
class SyncActivity extends ValueNotifier<Map<String, FolderActivity>> {
  SyncActivity() : super(const {});

  static const _portName = 'io.github.brunoamaral507.filebrowsersync.activity';

  /// Nothing heard from the background pass for this long: Android ended it
  /// without a goodbye. A slow network still reports every few seconds.
  static const _silence = Duration(seconds: 90);

  final _local = <String, FolderActivity>{};
  var _remote = const <String, FolderActivity>{};
  RawReceivePort? _port;
  Timer? _expiry;

  final _done = <(String, bool)>[];

  /// A file of this isolate's passes finished moving (name, upload).
  void fileDone(String name, bool upload) => _done.add((name, upload));

  /// The files finished since the last call.
  List<(String, bool)> takeDone() {
    final done = List.of(_done);
    _done.clear();
    return done;
  }

  /// What the background pass reported, while the app listens.
  Map<String, FolderActivity> get remote => _remote;

  /// What this isolate itself is doing.
  Map<String, FolderActivity> get local => Map.unmodifiable(_local);

  void set(String folderId, FolderActivity? activity) {
    activity == null ? _local.remove(folderId) : _local[folderId] = activity;
    _publish();
  }

  void _publish() => value = {..._remote, ..._local};

  /// The open app: shows the background pass too.
  void listenToBackground() {
    if (_port != null) return;
    final port = _port = RawReceivePort();
    port.handler = (Object? message) {
      _expiry?.cancel();
      _remote = {
        for (final m in (message as List).cast<List<Object?>>())
          m[0]! as String: FolderActivity(
            file: m[1] as String?,
            upload: m[2]! as bool,
            done: m[3]! as int,
            total: m[4]! as int,
            speed: m[5]! as int,
          ),
      };
      if (_remote.isNotEmpty) {
        _expiry = Timer(_silence, () {
          _remote = const {};
          _publish();
        });
      }
      _publish();
    };
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(port.sendPort, _portName);
  }

  void stopListening() {
    final port = _port;
    if (port == null) return;
    if (IsolateNameServer.lookupPortByName(_portName) == port.sendPort) {
      IsolateNameServer.removePortNameMapping(_portName);
    }
    port.close();
    _port = null;
    _expiry?.cancel();
  }

  /// The background pass: tells the app, if it is open.
  void reportToApp() => addListener(() {
    IsolateNameServer.lookupPortByName(_portName)?.send([
      for (final MapEntry(:key, value: a) in _local.entries)
        if (!a.queued) [key, a.file, a.upload, a.done, a.total, a.speed],
    ]);
  });
}

/// Turns byte counts into [FolderActivity], at most twice a second, with the
/// speed of the last few seconds.
class TransferMeter {
  TransferMeter(this._report, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final void Function(FolderActivity) _report;
  final DateTime Function() _now;
  String? _file;
  DateTime? _last;
  final _samples = <(DateTime, int)>[];

  void call(String file, bool upload, int done, int total) {
    final now = _now();
    if (file != _file) {
      _file = file;
      _last = null;
      _samples.clear();
    }
    // Going back (a piece sent again) would read as a negative speed.
    if (_samples.isNotEmpty && done < _samples.last.$2) _samples.clear();
    _samples.add((now, done));
    while (_samples.length > 2 &&
        now.difference(_samples.first.$1) > const Duration(seconds: 8)) {
      _samples.removeAt(0);
    }
    if (_last case final last?
        when done < total &&
            now.difference(last) < const Duration(milliseconds: 500)) {
      return;
    }
    _last = now;
    final ms = now.difference(_samples.first.$1).inMilliseconds;
    _report(
      FolderActivity(
        file: file,
        upload: upload,
        done: done,
        total: total,
        speed: ms < 1000 ? 0 : (done - _samples.first.$2) * 1000 ~/ ms,
      ),
    );
  }
}
