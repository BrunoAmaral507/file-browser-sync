import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'exceptions.dart';

/// Low-level HTTP client for the backend API: owns the base URL and current
/// auth token, and centralizes header/error handling so the domain-specific
/// *Api classes (AuthApi, FilesApi, SyncApi) only describe endpoints.
class LvApiClient {
  LvApiClient({required this.baseUrl, http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  /// Server URL the user typed in on the login screen, e.g.
  /// "https://nuvem.minhacasa.com" — self-hosted, not a fixed SaaS host.
  final String baseUrl;
  final http.Client _http;

  /// Set after a successful login/renew; sent as X-Auth on every request.
  String? token;

  /// Set by AuthApi.login() so this client can renew its own token
  /// proactively when the backend flags it via the X-Renew-Token response
  /// header (see server/http/auth.go's withUser: added when the token
  /// expires within an hour, or the user's permissions changed since it was
  /// issued). Without this, a session just silently 401s after
  /// DefaultTokenExpirationTime (2h) — nothing ever called /api/renew.
  Future<void> Function()? onRenewNeeded;

  Future<void>? _renewInFlight;

  void _maybeRenew(http.Response resp) {
    if (resp.headers['x-renew-token'] != 'true') return;
    final renew = onRenewNeeded;
    if (renew == null || _renewInFlight != null) return;
    _renewInFlight = renew().whenComplete(() => _renewInFlight = null);
  }

  // Uri.parse('$baseUrl$path') would re-interpret path's own special
  // characters as URI syntax instead of literal ones — a file or folder
  // named with a "#" gets truncated at it (parsed as a fragment marker), a
  // "?" can be swallowed into the query string, etc. Uri.replace(path:)
  // instead treats `path` as an already-decoded logical path and percent-
  // encodes it correctly (keeping "/" as segment separators, since it's
  // given as one path string rather than pathSegments) — the same
  // encoding a name with those characters needs to survive a round trip
  // through /api/resources, /api/raw, etc. Except "%": it keeps what looks
  // like an escape, so "a%20b.txt" reached the file "a b.txt".
  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse(baseUrl)
          .replace(path: path.replaceAll('%', '%25'), queryParameters: query);

  /// Same endpoint resolution as [_uri], but with the scheme swapped for its
  /// WebSocket equivalent (http→ws, https→wss) — for endpoints like
  /// /api/sync/events that upgrade the connection.
  Uri wsUri(String path) {
    final httpUri = _uri(path);
    return httpUri.replace(scheme: httpUri.scheme == 'https' ? 'wss' : 'ws');
  }

  Map<String, String> _headers({bool json = false}) {
    final headers = <String, String>{};
    final currentToken = token;
    if (currentToken != null) headers['X-Auth'] = currentToken;
    if (json) headers['Content-Type'] = 'application/json';
    return headers;
  }

  /// Decodes a response body as JSON, or throws [LvApiException] for any
  /// non-2xx status. Returns null for an empty (e.g. 204) body.
  dynamic _decode(http.Response resp) {
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LvApiException(
        resp.statusCode,
        resp.body.isNotEmpty ? resp.body : resp.reasonPhrase ?? 'erro',
      );
    }
    if (resp.bodyBytes.isEmpty) return null;
    final body = utf8.decode(resp.bodyBytes);
    // Some writes answer with plain text ("200 OK" from creating a folder
    // or a rename) — success, nothing to read. Parsing it as JSON used to
    // turn that success into a FormatException.
    if (!(resp.headers['content-type'] ?? '').contains('json')) {
      try {
        return jsonDecode(body);
      } on FormatException {
        return null;
      }
    }
    return jsonDecode(body);
  }

  /// A phone that lost its network gets no error, only silence, and a sync
  /// pass waiting for ever holds every folder behind it.
  static const _readLimit = Duration(seconds: 90);
  static const _writeLimit = Duration(minutes: 10);

  Future<dynamic> getJson(String path, {Map<String, String>? query}) async {
    final resp = await _http.get(_uri(path, query), headers: _headers());
    _maybeRenew(resp);
    return _decode(resp);
  }

  /// [onProgress] gets the bytes so far and the total (null when the
  /// server does not say).
  Future<List<int>> getBytes(
    String path, {
    void Function(int received, int? total)? onProgress,
  }) async {
    if (onProgress == null) {
      final resp = await _http.get(_uri(path), headers: _headers());
      _maybeRenew(resp);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw LvApiException(resp.statusCode, resp.reasonPhrase ?? 'erro');
      }
      return resp.bodyBytes;
    }
    final request = http.Request('GET', _uri(path))..headers.addAll(_headers());
    final resp = await _http.send(request);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LvApiException(resp.statusCode, resp.reasonPhrase ?? 'erro');
    }
    final bytes = <int>[];
    await for (final chunk in resp.stream) {
      bytes.addAll(chunk);
      onProgress(bytes.length, resp.contentLength);
    }
    return bytes;
  }

  /// The body as a stream, for a file too big to hold in memory — the read
  /// counterpart of [postStream], and the reason [getBytes] must not be
  /// used by the sync engines: a phone video is routinely hundreds of
  /// megabytes, and buffering one runs the app out of heap. The caller
  /// drains the stream (typically straight into a file).
  Future<Stream<List<int>>> getStream(String path) async {
    final request = http.Request('GET', _uri(path))..headers.addAll(_headers());
    final resp = await _http.send(request).timeout(_readLimit);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LvApiException(resp.statusCode, resp.reasonPhrase ?? 'erro');
    }
    if (resp.headers['x-renew-token'] == 'true') {
      final renew = onRenewNeeded;
      if (renew != null && _renewInFlight == null) {
        _renewInFlight = renew().whenComplete(() => _renewInFlight = null);
      }
    }
    return resp.stream;
  }

  /// Login/renew return a bare JWT as text/plain, not JSON — this is the
  /// one place the backend contract isn't JSON-in-JSON-out.
  Future<String> postText(String path, {Object? body}) async {
    final resp = await _http.post(
      _uri(path),
      headers: _headers(json: body != null),
      body: body != null ? jsonEncode(body) : null,
    );
    _maybeRenew(resp);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LvApiException(
        resp.statusCode,
        resp.body.isNotEmpty ? resp.body : resp.reasonPhrase ?? 'erro',
      );
    }
    return utf8.decode(resp.bodyBytes);
  }

  Future<dynamic> postJson(String path, {Object? body}) async {
    final resp = await _http
        .post(
          _uri(path),
          headers: _headers(json: body != null),
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(_writeLimit);
    _maybeRenew(resp);
    return _decode(resp);
  }

  Future<dynamic> putJson(String path, {Object? body}) async {
    final resp = await _http.put(
      _uri(path),
      headers: _headers(json: body != null),
      body: body != null ? jsonEncode(body) : null,
    );
    _maybeRenew(resp);
    return _decode(resp);
  }

  /// POST with a raw byte body and ?override=true — what /api/resources{path}
  /// expects to create OR overwrite a file's content in one call (see
  /// server/http/resource.go resourcePostHandler; PUT on that same
  /// route is edit-only and 404s on a path that doesn't exist yet, which a
  /// sync engine can't know in advance without an extra round-trip). Every
  /// other write endpoint here speaks JSON — this one doesn't.
  /// Uploads [length] bytes read from [body] without ever holding the whole
  /// file in memory — what [postBytes] does. A phone video is routinely
  /// hundreds of megabytes, and buffering one would run the app out of
  /// heap long before the upload finished.
  /// Returns the ETag of what was written, if any.
  Future<String?> postStream(
    String path,
    Stream<List<int>> body,
    int length,
  ) async {
    final request = http.StreamedRequest(
      'POST',
      _uri(path, {'override': 'true'}),
    );
    request.headers.addAll(_headers());
    // Set, so the server gets a plain sized POST instead of a chunked one.
    request.contentLength = length;
    unawaited(
      body
          .forEach(request.sink.add)
          .then<void>(
            (_) => request.sink.close(),
            onError: (Object e, StackTrace st) {
              request.sink.addError(e, st);
              return request.sink.close();
            },
          ),
    );
    final resp = await http.Response.fromStream(
      await _http.send(request).timeout(_writeLimit),
    );
    _maybeRenew(resp);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LvApiException(
        resp.statusCode,
        resp.body.isNotEmpty ? resp.body : resp.reasonPhrase ?? 'erro',
      );
    }
    return resp.headers['etag'];
  }

  /// One request of the resumable upload protocol (/api/tus), for the upload
  /// named [key]: POST opens it, HEAD asks how far it got, PATCH sends
  /// [bytes] from [offset]. Returns how many bytes the server has.
  /// How long a tus request may go without moving a byte.
  static Duration tusStall = const Duration(seconds: 60);

  Future<int> tus(
    String method,
    String path, {
    required String key,
    int? length,
    int? offset,
    Uint8List? bytes,
    void Function(int sent)? onSent,
  }) async {
    // A connection that goes silent gives no error: on 2026-12-01 a piece
    // hung, and each retry hung again for 5 min, half an hour in all. Now
    // nothing moving for [tusStall] ends the request — and aborting closes
    // that connection, so the retry opens a new one.
    final stalled = Completer<void>();
    Timer? idle;
    void moved() {
      idle?.cancel();
      idle = Timer(tusStall, () {
        if (!stalled.isCompleted) stalled.complete();
      });
    }

    final request =
        http.AbortableStreamedRequest(
            method,
            _uri(
              path,
              method == 'POST' ? {'override': 'true'} : {'upload': key},
            ),
            abortTrigger: stalled.future,
          )
          ..headers.addAll(_headers())
          ..headers['Tus-Resumable'] = '1.0.0';
    request.contentLength = bytes?.length ?? 0;
    if (method == 'POST') {
      request.headers['Upload-Length'] = '$length';
      request.headers['Upload-Key'] = key;
    }
    if (method == 'PATCH') {
      request.headers['Upload-Offset'] = '$offset';
      request.headers['Content-Type'] = 'application/offset+octet-stream';
    }
    Stream<List<int>> body() async* {
      const part = 256 * 1024;
      for (var i = 0; i < (bytes?.length ?? 0); i += part) {
        final end = min(i + part, bytes!.length);
        yield Uint8List.sublistView(bytes, i, end);
        moved();
        onSent?.call(end);
      }
    }

    moved();

    unawaited(
      request.sink
          .addStream(body())
          .then<void>((_) => request.sink.close(), onError: (_) {}),
    );
    final http.Response resp;
    try {
      resp = await http.Response.fromStream(await _http.send(request));
    } on http.RequestAbortedException {
      throw TimeoutException('nothing moved', tusStall);
    } finally {
      idle?.cancel();
    }
    _maybeRenew(resp);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LvApiException(
        resp.statusCode,
        resp.body.isNotEmpty ? resp.body : resp.reasonPhrase ?? 'erro',
      );
    }
    // Another upload at the same path: not ours to continue.
    if (method == 'HEAD' && resp.headers['upload-key'] != key) {
      throw LvApiException(404, 'not this upload');
    }
    return int.tryParse(resp.headers['upload-offset'] ?? '') ?? 0;
  }

  Future<void> postBytes(String path, List<int> bytes) async {
    final resp = await _http.post(
      _uri(path, {'override': 'true'}),
      headers: _headers(),
      body: bytes,
    );
    _maybeRenew(resp);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw LvApiException(
        resp.statusCode,
        resp.body.isNotEmpty ? resp.body : resp.reasonPhrase ?? 'erro',
      );
    }
  }

  Future<dynamic> patchJson(String path, {Map<String, String>? query}) async {
    final resp = await _http.patch(_uri(path, query), headers: _headers());
    _maybeRenew(resp);
    return _decode(resp);
  }

  Future<dynamic> deleteJson(String path, {Map<String, String>? query}) async {
    final resp = await _http
        .delete(_uri(path, query), headers: _headers())
        .timeout(_writeLimit);
    _maybeRenew(resp);
    return _decode(resp);
  }

  void close() => _http.close();
}
