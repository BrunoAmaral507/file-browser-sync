import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';

import 'api_client.dart';
import 'models/sync_models.dart';

/// How long to wait before retrying a dropped /api/sync/events connection.
/// No exponential backoff — this is a live-status nicety, not a critical
/// channel, so a plain fixed delay is simplest and good enough.
const _reconnectDelay = Duration(seconds: 5);

/// Wraps the /api/sync/events WebSocket as a broadcast [Stream] of
/// [LvSyncEvent], reconnecting on drop. One instance is meant to be shared
/// for the app session's lifetime (see [SyncApi.watchEvents]) rather than
/// created per screen — [connect] is idempotent, returning the same stream
/// while a connection is already open or being retried.
class SyncEventsClient {
  SyncEventsClient(this._client);

  final LvApiClient _client;
  IOWebSocketChannel? _channel;
  StreamController<LvSyncEvent>? _controller;
  Timer? _reconnectTimer;

  Stream<LvSyncEvent> connect() {
    final controller = _controller;
    if (controller != null && !controller.isClosed) return controller.stream;

    _controller = StreamController<LvSyncEvent>.broadcast(onCancel: close);
    _dial();
    return _controller!.stream;
  }

  void _dial() {
    // The previous channel is, in practice, already dead by the time _dial
    // runs again (it's the onError/onDone from THIS same channel that
    // triggers the reconnect that calls it) — but closing it explicitly
    // costs nothing and removes any doubt.
    _channel?.sink.close();
    final channel = IOWebSocketChannel.connect(
      _client.wsUri('/api/sync/events'),
      headers: {'X-Auth': _client.token ?? ''},
    );
    _channel = channel;

    channel.stream.listen(
      (raw) {
        try {
          final json = jsonDecode(raw as String) as Map<String, dynamic>;
          _controller?.add(LvSyncEvent.fromJson(json));
        } catch (_) {
          // One malformed line shouldn't kill an otherwise-live stream.
        }
      },
      onError: (_) => _scheduleReconnect(),
      onDone: _scheduleReconnect,
    );
  }

  void _scheduleReconnect() {
    final controller = _controller;
    if (controller == null || controller.isClosed) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(_reconnectDelay, _dial);
  }

  void close() {
    _reconnectTimer?.cancel();
    _channel?.sink.close();
    _channel = null;
    _controller?.close();
    _controller = null;
  }
}
