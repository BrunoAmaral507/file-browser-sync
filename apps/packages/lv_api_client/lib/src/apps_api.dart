import 'api_client.dart';

/// One installer the server offers (`GET /api/apps/`, filled by
/// scripts/publish-apps.sh) — the same list as the web's Dispositivos page.
class LvInstaller {
  const LvInstaller({
    required this.name,
    required this.platform,
    required this.kind,
    required this.size,
  });

  factory LvInstaller.fromJson(Map<String, dynamic> json) => LvInstaller(
    name: json['name'] as String,
    platform: json['platform'] as String? ?? '',
    kind: json['kind'] as String? ?? '',
    size: (json['size'] as num?)?.toInt() ?? 0,
  );

  final String name;

  /// "linux", "android", "windows".
  final String platform;

  /// "deb", "appimage", "apk", "exe", "msi".
  final String kind;
  final int size;

  /// The version in the file name ("file-browser-sync_0.2.0_amd64.deb" →
  /// "0.2.0"), null if it has none.
  String? get version => RegExp(r'\d+\.\d+\.\d+').firstMatch(name)?[0];
}

/// Compares "1.2.10" with "1.2.9" number by number (not as text).
int compareVersions(String a, String b) {
  List<int> parts(String v) =>
      v.split('+').first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// The installer of [kind] newer than [current], if the server has one.
LvInstaller? newerInstaller(
  List<LvInstaller> installers, {
  required String kind,
  required String current,
}) {
  LvInstaller? best;
  for (final i in installers) {
    final v = i.version;
    if (i.kind != kind || v == null || compareVersions(v, current) <= 0) {
      continue;
    }
    if (best == null || compareVersions(v, best.version!) > 0) best = i;
  }
  return best;
}

class AppsApi {
  AppsApi(this._client);

  final LvApiClient _client;

  Future<List<LvInstaller>> list() async {
    final json = await _client.getJson('/api/apps/');
    return [
      for (final e in (json as List<dynamic>? ?? const []))
        LvInstaller.fromJson(e as Map<String, dynamic>),
    ];
  }

  /// The installer, streamed — what a phone has to use: a 56 MB APK held
  /// whole in the heap is what gets the app killed mid-download. No
  /// progress callback, because the stream's own reader counts the bytes.
  Future<Stream<List<int>>> downloadStream(String name) =>
      _client.getStream('/api/apps/${Uri.encodeComponent(name)}');

  /// The installer's bytes (tens of MB — kept in memory, then written by
  /// the caller). Fine on a desktop, which also wants [onProgress] for the
  /// bar; on Android use [downloadStream].
  Future<List<int>> download(
    String name, {
    void Function(int received, int? total)? onProgress,
  }) => _client.getBytes(
    '/api/apps/${Uri.encodeComponent(name)}',
    onProgress: onProgress,
  );
}
