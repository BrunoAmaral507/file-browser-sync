import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

/// Only one sync pass at a time in the whole app: the open app and
/// WorkManager's isolate run in the same process and used to send the same
/// file at once (2026-12-01). A file lock would not do — those belong to the
/// process, so two isolates of it both get in.
class PassLock {
  PassLock._(this._port);

  static const name = 'io.github.brunoamaral507.filebrowsersync.pass';

  static const _yield = 'yield';

  final RawReceivePort _port;

  /// The open app asked for the turn ([askToYield]); only the background
  /// pass heeds it.
  bool yieldAsked = false;

  /// Null when a pass is running somewhere else.
  static Future<PassLock?> tryAcquire({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final port = RawReceivePort();
    final lock = PassLock._(port);
    port.handler = (Object? message) {
      if (message is SendPort) message.send(true);
      if (message == _yield) lock.yieldAsked = true;
    };
    if (IsolateNameServer.registerPortWithName(port.sendPort, name)) {
      return lock;
    }
    final holder = IsolateNameServer.lookupPortByName(name);
    if (holder != null && await _answers(holder, timeout)) {
      port.close();
      return null;
    }
    // Android ended the isolate that held it. Only its own mapping is
    // removed: meanwhile another one may have taken the lock.
    if (IsolateNameServer.lookupPortByName(name) == holder) {
      IsolateNameServer.removePortNameMapping(name);
    }
    if (IsolateNameServer.registerPortWithName(port.sendPort, name)) {
      return lock;
    }
    port.close();
    return null;
  }

  /// Asks whoever holds the lock to stop at the next safe point.
  static void askToYield() =>
      IsolateNameServer.lookupPortByName(name)?.send(_yield);

  static Future<PassLock> acquire() async {
    for (;;) {
      final lock = await tryAcquire();
      if (lock != null) return lock;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  static Future<bool> _answers(SendPort holder, Duration timeout) async {
    final reply = ReceivePort();
    try {
      holder.send(reply.sendPort);
      await reply.first.timeout(timeout);
      return true;
    } on TimeoutException {
      return false;
    } finally {
      reply.close();
    }
  }

  void release() {
    if (IsolateNameServer.lookupPortByName(name) == _port.sendPort) {
      IsolateNameServer.removePortNameMapping(name);
    }
    _port.close();
  }
}
