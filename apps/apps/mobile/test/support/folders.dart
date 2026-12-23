import 'dart:convert';
import 'dart:io';

/// The two folder screens are the two halves of one list, so they are
/// tested against the same stand-in server and the same real
/// SyncStateStore file — the split between them is exactly which folder
/// IDs that file holds.
Map<String, dynamic> folderJson(
  String id, {
  String label = '',
  String path = '/x',
  String mode = 'bidirecional',
  bool paused = false,
  String? access,
  String? ownerName,
}) => {
  'id': id,
  'ownerUserId': 1,
  'stFolderId': 'st-$id',
  'label': label,
  'path': path,
  'mode': mode,
  'paused': paused,
  'createdAt': '2026-10-01T10:00:00Z',
  'access': ?access,
  'ownerName': ?ownerName,
};

/// Records every request so a test can prove what was NOT called — the
/// point of "Parar de sincronizar neste celular" is that it reaches no
/// endpoint at all.
class FakeServer {
  FakeServer(this._server, this.folders);

  final HttpServer _server;
  final List<Map<String, dynamic>> folders;
  final List<String> requests = [];

  /// Folder names (ending in "/") and files, by listed path ("/", "/Fotos/").
  Map<String, List<String>> tree = {};

  static Map<String, dynamic> _entry(
    String path, [
    List<String> items = const [],
  ]) => {
    'path': path,
    'name': path.split('/').lastWhere((s) => s.isNotEmpty, orElse: () => ''),
    'size': 0,
    'modified': '2026-10-01T10:00:00Z',
    'isDir': path.endsWith('/'),
    'items': [for (final i in items) _entry('$path$i')],
  };

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  static Future<FakeServer> start(List<Map<String, dynamic>> folders) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = FakeServer(server, folders);
    server.listen((req) async {
      fake.requests.add('${req.method} ${req.uri.path}');
      final listed = req.uri.path.replaceFirst('/api/resources', '');
      final Object body = switch (req.uri.path) {
        _ when fake.tree.containsKey(listed) => _entry(
          listed,
          fake.tree[listed]!,
        ),
        '/api/sync/folders' => fake.folders,
        '/api/sync/retention' => {
          'policy': {'keepPerFile': 5, 'countsTowardQuota': true},
          'versions': 0,
          'bytes': 0,
          'deletedFiles': 0,
        },
        _ => {'used': 1, 'total': 1000, 'quota': true},
      };
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(body));
      await req.response.close();
    });
    return fake;
  }

  Future<void> close() => _server.close(force: true);
}
