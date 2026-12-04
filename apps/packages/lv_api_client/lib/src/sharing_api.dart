import 'api_client.dart';

/// Someone else's folder or file shared with this user — directly or
/// through one of their groups ("Compartilhado comigo",
/// server/http/grants.go). Browse it with `FilesApi.shared(client, id)`.
class LvSharedItem {
  const LvSharedItem({
    required this.id,
    required this.name,
    required this.isDir,
    required this.canEdit,
    required this.owner,
    this.via,
  });

  factory LvSharedItem.fromJson(Map<String, dynamic> json) => LvSharedItem(
    id: (json['id'] as num).toInt(),
    name: json['name'] as String? ?? '',
    isDir: json['isDir'] as bool? ?? false,
    canEdit: json['mode'] == 'write',
    owner:
        (json['owner'] as Map<String, dynamic>?)?['username'] as String? ?? '',
    via: json['via'] as String?,
  );

  final int id;
  final String name;
  final bool isDir;

  /// "Pode editar" (otherwise "Pode ver").
  final bool canEdit;

  /// Who shared it (username).
  final String owner;

  /// The group it came through, when not shared with this user directly.
  final String? via;
}

class SharingApi {
  SharingApi(this._client);

  final LvApiClient _client;

  /// What others shared with me.
  Future<List<LvSharedItem>> sharedWithMe() async {
    final json = await _client.getJson('/api/shared');
    return [
      for (final e in (json as List<dynamic>? ?? const []))
        LvSharedItem.fromJson(e as Map<String, dynamic>),
    ];
  }
}
