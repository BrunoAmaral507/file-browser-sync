import 'dart:typed_data';

import 'api_client.dart';
import 'exceptions.dart';
import 'friendly_error.dart';
import 'models/file_entry.dart';

/// Wraps GET /api/resources (listing/info) and GET /api/raw (content bytes).
/// path is always a virtual path relative to the user's scope, "/"-separated,
/// starting with "/" — e.g. "/", "/Fotos", "/Fotos/praia.jpg".
class FilesApi {
  /// [base] "/api" for the user's own files; "/api/shared/{grant}" for an
  /// item someone shared with them (same endpoints, reached through the
  /// share — server/http/grants.go). See [FilesApi.shared].
  FilesApi(this._client, {this.base = '/api'});

  /// The files of what someone shared with this user ("Compartilhado
  /// comigo"), [grant] being its id.
  FilesApi.shared(LvApiClient client, int grant)
    : this(client, base: '/api/shared/$grant');

  final LvApiClient _client;
  final String base;

  /// The same login, through share [grant] (see [FilesApi.shared]).
  FilesApi forShare(int grant) => FilesApi.shared(_client, grant);

  Future<FileEntry> get(String path) async {
    final json = await _client.getJson('$base/resources$path');
    return FileEntry.fromJson(json as Map<String, dynamic>);
  }

  Future<List<int>> raw(String path) => _client.getBytes('$base/raw$path');

  /// Same as [raw], but streamed — for a file too big to hold in memory,
  /// the read counterpart of [uploadStream].
  Future<Stream<List<int>>> rawStream(String path) =>
      _client.getStream('$base/raw$path');

  /// Plain POST+override, not the resumable /api/tus flow — fine for the
  /// file sizes a background polling sync deals with (see
  /// PollingSyncEngine in the mobile app); /api/tus exists for the web UI's
  /// large-file progress/resume UX.
  Future<void> upload(String path, List<int> bytes) =>
      _client.postBytes('$base/resources$path', bytes);

  /// Same as [upload], but streamed from [body] — for a file too big to
  /// hold in memory, such as a video from the camera roll.
  /// For anything that may be over [uploadChunk], see [uploadFile].
  ///
  /// Returns the modification time the server gave the file, null when it
  /// did not say. It comes in the ETag: 16 hex digits of nanoseconds, then
  /// the size (server/http/resource.go).
  Future<DateTime?> uploadStream(
    String path,
    Stream<List<int>> body,
    int length,
  ) async {
    final etag = await _client.postStream('$base/resources$path', body, length);
    final hex = RegExp('^"([0-9a-f]{16})').firstMatch(etag ?? '')?.group(1);
    return hex == null
        ? null
        : DateTime.fromMicrosecondsSinceEpoch(
            int.parse(hex, radix: 16) ~/ 1000,
          );
  }

  /// Sends a file of [length] bytes, in pieces when it is over one chunk:
  /// proxies limit the size of a single request (Cloudflare's free plan,
  /// 100 MB), and a piece that fails is tried again on its own.
  ///
  /// [key] names this very content (letters, digits, "-" and "_"): an
  /// upload left unfinished under the same key continues from where the
  /// server has it, even in another run of the app. [open] reads the file
  /// from a byte on; [unchanged] is asked before the last piece, the one
  /// that makes the file real on the server. Returns what [uploadStream]
  /// does; null when it went in pieces.
  Future<DateTime?> uploadFile(
    String path, {
    required int length,
    required String key,
    required Stream<List<int>> Function(int start) open,
    Future<bool> Function()? unchanged,
    void Function(int sent)? onProgress,
  }) async {
    if (length <= uploadChunk) {
      final at = await uploadStream(path, open(0), length);
      onProgress?.call(length);
      return at;
    }
    final url = '$base/tus$path';

    Future<int> start() async {
      try {
        return await _client.tus('HEAD', url, key: key);
      } on LvApiException catch (e) {
        // 404 never started (or expired), 423 another upload took the path.
        if (e.statusCode != 404 && e.statusCode != 423) rethrow;
        await _client.tus('POST', url, key: key, length: length);
        return 0;
      }
    }

    var failures = 0;
    var best = -1;
    for (;;) {
      try {
        var sent = await start();
        if (sent > best) {
          best = sent;
          failures = 0;
        }
        onProgress?.call(sent);
        final buffer = BytesBuilder(copy: false);
        Future<void> flush(Uint8List piece) async {
          final from = sent;
          final at = await _client.tus(
            'PATCH',
            url,
            key: key,
            offset: from,
            bytes: piece,
            onSent: (n) => onProgress?.call(from + n),
          );
          sent += piece.length;
          if (at != sent) throw StateError('server has $at of $sent bytes');
          best = sent;
          failures = 0;
        }

        await for (final part in open(sent)) {
          buffer.add(part);
          // A file that grew meanwhile must not be sent cut at the old size.
          if (sent + buffer.length > length) {
            throw StateError('file changed while being sent');
          }
          while (buffer.length > uploadChunk) {
            final all = buffer.takeBytes();
            await flush(Uint8List.sublistView(all, 0, uploadChunk));
            buffer.add(Uint8List.sublistView(all, uploadChunk));
          }
        }
        if (sent + buffer.length != length ||
            (unchanged != null && !await unchanged())) {
          throw StateError('file changed while being sent');
        }
        await flush(buffer.takeBytes());
        return null;
      } catch (e) {
        // 409: a piece whose answer got lost did arrive; ask again where
        // the server is. 404: the server restarted and forgot the upload.
        // A renamed synced folder: this address never works again, only the
        // next pass knows the new one.
        final again =
            isConnectionError(e) &&
                !(e is LvApiException &&
                    e.message.contains('(former synced path)')) ||
            e is LvApiException && (e.statusCode == 409 || e.statusCode == 404);
        if (!again || failures >= uploadRetries.length) rethrow;
        await Future<void>.delayed(uploadRetries[failures++]);
      }
    }
  }

  /// Waits between tries while no byte gets through. Short in total: the
  /// next pass continues from the same place anyway.
  static List<Duration> uploadRetries = const [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
  ];

  /// The web's piece size too (settings.Tus.ChunkSize default).
  static const uploadChunk = 10 * 1024 * 1024;

  Future<void> createDirectory(String path) =>
      _client.postJson('$base/resources${_ensureTrailingSlash(path)}');

  Future<void> delete(String path) =>
      _client.deleteJson('$base/resources$path');

  /// Total bytes and files under the folder at [path] (`GET /api/size`);
  /// partial = the server stopped counting at its time limit, so bytes is
  /// a minimum.
  Future<({int bytes, int files, bool partial})> size(String path) async {
    final json =
        await _client.getJson('$base/size$path') as Map<String, dynamic>;
    return (
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      files: (json['files'] as num?)?.toInt() ?? 0,
      partial: json['partial'] == true,
    );
  }

  /// Moves/renames [from] to [to] (both virtual paths). Never overwrites:
  /// an existing [to] fails with 409. The server unescapes `destination`
  /// once more after reading it (http/resource.go), as the web sends it
  /// encoded twice — so it is encoded here too, or a name with "%" or "+"
  /// would arrive changed.
  Future<void> rename(String from, String to) => _client.patchJson(
    '$base/resources$from',
    query: {
      'action': 'rename',
      'destination': Uri.encodeComponent(to),
      'override': 'false',
      'rename': 'false',
    },
  );

  static String _ensureTrailingSlash(String path) =>
      path.endsWith('/') ? path : '$path/';
}
