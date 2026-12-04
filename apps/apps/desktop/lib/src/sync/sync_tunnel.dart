import 'dart:async';
import 'dart:io';

/// Carries the local Syncthing's connections over the server's own HTTPS:
/// listens on this machine only, and each connection accepted becomes one
/// authenticated WebSocket (SyncApi.openTunnel). Syncthing sees a plain
/// address and needs no change; its own TLS runs inside.
class SyncTunnel {
  SyncTunnel(this._openWebSocket, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Future<WebSocket> Function() _openWebSocket;
  final DateTime Function() _now;
  final _sockets = <Socket>{};

  // Syncthing dials every few seconds; a server that is down, or a session
  // that expired, must not be asked that often.
  int _failures = 0;
  DateTime? _retryAt;
  ServerSocket? _listener;

  String get address => 'tcp://127.0.0.1:${_listener!.port}';

  int get openCount => _sockets.length;

  Future<void> start() async {
    if (_listener != null) return;
    final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _listener = listener;
    listener.listen((socket) => unawaited(_carry(socket)));
  }

  Future<void> _carry(Socket socket) async {
    if (_retryAt case final at? when _now().isBefore(at)) {
      unawaited(socket.done.then((_) {}, onError: (_) {}));
      socket.destroy();
      return;
    }
    _sockets.add(socket);
    // A write failing after the socket is gone surfaces here, with nobody
    // else listening.
    unawaited(socket.done.then((_) {}, onError: (_) {}));
    WebSocket? ws;
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
      try {
        ws = await _openWebSocket();
        _failures = 0;
        _retryAt = null;
      } catch (_) {
        _failures++;
        final wait = (5 * _failures).clamp(5, 30);
        _retryAt = _now().add(Duration(seconds: wait));
        rethrow;
      }
      // addStream both ways, so a slow end holds the other back instead of
      // the difference piling up in memory.
      final up = ws.addStream(socket).then((_) {}, onError: (_) {});
      final down = socket
          .addStream(ws.cast<List<int>>())
          .then((_) {}, onError: (_) {});
      await Future.any([up, down]);
      // Ends [up] when it was the far side that closed: a WebSocket refuses
      // to close while a stream is being added to it.
      socket.destroy();
      await up;
    } catch (_) {
      // Server unreachable or session expired: Syncthing redials on its own.
    } finally {
      _sockets.remove(socket);
      socket.destroy();
      if (ws != null) unawaited(ws.close().then((_) {}, onError: (_) {}));
    }
  }

  /// Ends what is open; new connections are still accepted.
  void drop() {
    for (final socket in _sockets.toList()) {
      socket.destroy();
    }
  }

  Future<void> stop() async {
    await _listener?.close();
    _listener = null;
    drop();
  }
}
