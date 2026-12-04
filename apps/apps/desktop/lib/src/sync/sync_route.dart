/// Which way the local Syncthing reaches the server: straight to its sync
/// address when that answers (a LAN, or a published port), otherwise through
/// the HTTPS tunnel.
///
/// Chosen here because Syncthing cannot: the tunnel is a loopback address,
/// which it ranks as LAN — ahead of, or level with, the direct one.
class SyncRoute {
  SyncRoute({
    required this.direct,
    required this.tunnel,
    required this.reachable,
    required this.connected,
    required this.apply,
    required this.dropTunnel,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Empty when the server reports none.
  String direct;

  /// Null when the server is too old to have one.
  final String? tunnel;

  /// Whether something answers at [direct].
  final Future<bool> Function(String direct) reachable;

  /// Whether the server is connected; null when the engine did not say.
  final Future<bool?> Function() connected;

  final Future<void> Function(List<String> addresses) apply;
  final void Function() dropTunnel;
  final DateTime Function() _now;

  static const _firstRetry = Duration(minutes: 5);
  static const _maxRetry = Duration(hours: 1);

  bool usingTunnel = false;
  int _misses = 0;
  Duration _retry = _firstRetry;
  DateTime? _nextProbe;

  /// "dynamic" stays in front so discovery still answers on a LAN where the
  /// server is reachable by some other address.
  List<String> get addresses => [
    'dynamic',
    if (usingTunnel) tunnel! else if (direct.isNotEmpty) direct,
  ];

  Future<void> start() async {
    if (tunnel != null && (direct.isEmpty || !await reachable(direct))) {
      usingTunnel = true;
      _nextProbe = _now().add(_retry);
    }
    await apply(addresses);
  }

  /// Called every few seconds.
  Future<void> tick() async {
    if (tunnel == null) return;
    if (!usingTunnel) {
      final up = await connected();
      if (up == null) return;
      if (up) {
        _misses = 0;
        _retry = _firstRetry;
        return;
      }
      // Two in a row: one can be a reconnection under way.
      if (++_misses < 2) return;
      usingTunnel = true;
      _misses = 0;
      _nextProbe = _now().add(_retry);
      await apply(addresses);
      return;
    }
    if (direct.isEmpty || _now().isBefore(_nextProbe!)) return;
    _nextProbe = _now().add(_retry);
    if (!await reachable(direct)) return;
    usingTunnel = false;
    // Longer each time: something answering at a private address on another
    // network need not be our server, and each try interrupts the tunnel.
    final next = _retry * 2;
    _retry = next > _maxRetry ? _maxRetry : next;
    await apply(addresses);
    dropTunnel();
  }
}
