import 'dart:async';
import 'dart:convert';
import 'dart:io' show FileSystemException, SocketException;
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

// The phone's auto-upload used to read every asset whole into memory
// (AssetEntity.originBytes) before sending it. That was defensible while it
// only ever sent photos; it is not once videos are included, where a single
// file is routinely hundreds of megabytes. These cover the streamed path
// that replaced it.
void main() {
  test(
    'uploadStream sends the bytes it was given, with a content length',
    () async {
      final chunks = [
        utf8.encode('primeiro pedaco '),
        utf8.encode('segundo pedaco'),
      ];
      final whole = [...chunks[0], ...chunks[1]];

      late int? sentLength;
      late String sentPath;
      late String sentMethod;
      List<int> received = const [];

      final mockClient = MockClient.streaming((request, bodyStream) async {
        sentLength = request.contentLength;
        sentPath = request.url.path;
        sentMethod = request.method;
        received = await bodyStream.toBytes();
        return http.StreamedResponse(const Stream.empty(), 200);
      });
      final client = LvApiClient(
        baseUrl: 'http://fake.local',
        httpClient: mockClient,
      );

      await FilesApi(client).uploadStream(
        '/Fotos do celular/1_VID_0001.mp4',
        Stream.fromIterable(chunks),
        whole.length,
      );

      expect(received, whole);
      expect(sentMethod, 'POST');
      // Percent-encoded by the client, with "/" kept as the separator.
      expect(sentPath, '/api/resources/Fotos%20do%20celular/1_VID_0001.mp4');
      expect(
        sentLength,
        whole.length,
        reason:
            'without a content length the request goes out chunked, and the '
            'server gets no size up front',
      );
    },
  );

  test('uploadStream reports a refusal from the server', () async {
    final mockClient = MockClient.streaming(
      (request, bodyStream) async => http.StreamedResponse(
        Stream.value(utf8.encode('quota exceeded')),
        507,
      ),
    );
    final client = LvApiClient(
      baseUrl: 'http://fake.local',
      httpClient: mockClient,
    );

    await expectLater(
      FilesApi(client).uploadStream(
        '/Fotos do celular/x.mp4',
        Stream.value(utf8.encode('x')),
        1,
      ),
      throwsA(
        isA<LvApiException>().having((e) => e.statusCode, 'statusCode', 507),
      ),
    );
  });

  // The server's side of /api/tus, as much of it as the client relies on.
  _Tus tusServer() => _Tus();
  Uint8List big(int n) => Uint8List.fromList(List.generate(n, (i) => i % 251));
  Stream<List<int>> parts(Uint8List all, int size, [int from = 0]) async* {
    for (var i = from; i < all.length; i += size) {
      yield Uint8List.sublistView(all, i, min(i + size, all.length));
    }
  }

  const chunk = FilesApi.uploadChunk;
  setUp(() => FilesApi.uploadRetries = List.filled(3, Duration.zero));

  Future<void> send(
    _Tus s,
    Uint8List data, {
    int part = 65536,
    int? length,
    String key = 'k1',
    Future<bool> Function()? unchanged,
    void Function(int)? onProgress,
  }) => s.files.uploadFile(
    '/V/a b.mp4',
    length: length ?? data.length,
    key: key,
    open: (from) => parts(data, part, from),
    unchanged: unchanged,
    onProgress: onProgress,
  );

  for (final (size, part, pieces) in [
    (chunk + 1, 65536, 2),
    (2 * chunk, 65536, 2),
    (3 * chunk + 7, 999983, 4),
    (2 * chunk + 5, 3 * chunk, 3), // one read bigger than a piece
  ]) {
    test('a file of $size bytes goes in $pieces pieces, intact', () async {
      final s = tusServer();
      final data = big(size);
      final progress = <int>[];
      await send(s, data, part: part, onProgress: progress.add);
      expect(s.log.take(2), ['HEAD', 'POST']);
      expect(s.patches, pieces);
      expect(s.done, data);
      expect(progress.last, size);
      expect([...progress]..sort(), progress);
    });
  }

  test('a small file is a plain POST', () async {
    final s = tusServer();
    await send(s, big(100));
    expect(s.log, ['POST /api/resources/V/a%20b.mp4']);
  });

  test('a dropped piece is sent again, not the whole file', () async {
    final s = tusServer()..dropPatch = {1, 2};
    final data = big(3 * chunk + 9);
    await send(s, data);
    expect(s.done, data);
    expect(s.log.where((m) => m == 'POST'), hasLength(1));
    expect(s.patches, 4 + 2);
  });

  test(
    'a piece that arrived but whose answer was lost is not doubled',
    () async {
      final s = tusServer()..loseAnswer = {1};
      final data = big(3 * chunk);
      await send(s, data);
      expect(s.done, data);
      expect(s.patches, 3);
    },
  );

  test('half a piece arrived: continues from that byte', () async {
    final s = tusServer()..halfPatch = {1};
    final data = big(3 * chunk);
    await send(s, data);
    expect(s.done, data);
  });

  test('gives up, and the next run continues from where it stopped', () async {
    final s = tusServer()..dropPatch = {2, 3, 4, 5};
    final data = big(4 * chunk);
    await expectLater(send(s, data), throwsA(predicate(isConnectionError)));
    expect(s.stored.length, 2 * chunk);
    s.log.clear();
    await send(s, data);
    expect(s.done, data);
    expect(s.log, isNot(contains('POST')));
  });

  test('another version of the file never continues the first', () async {
    final s = tusServer()..dropPatch = {1, 2, 3, 4};
    await expectLater(send(s, big(3 * chunk)), throwsA(anything));
    final other = Uint8List.fromList(big(3 * chunk).reversed.toList());
    await send(s, other, key: 'k2');
    expect(s.done, other);
  });

  test('the server forgot the upload halfway: starts over, intact', () async {
    final s = tusServer()..forgetAt = 2;
    final data = big(3 * chunk);
    await send(s, data);
    expect(s.done, data);
  });

  test('a refused piece stops the upload', () async {
    final s = tusServer()..refuse = 507;
    await expectLater(
      send(s, big(3 * chunk)),
      throwsA(isA<LvApiException>().having((e) => e.statusCode, 'code', 507)),
    );
    expect(s.patches, 1);
  });

  // Trying again took 33 s, at an address that never works again.
  test('the synced folder was renamed: stops at once, as offline', () async {
    final s = tusServer()
      ..refuse = 503
      ..refusal = '503 Service Unavailable (former synced path)';
    await expectLater(
      send(s, big(3 * chunk)),
      throwsA(predicate<Object>(isConnectionError)),
    );
    expect(s.patches, 1);
  });

  // The server puts the file in place when the declared length arrives: a
  // file that changed meanwhile must never complete.
  for (final delta in [-1, 1]) {
    test('a file that changed size ($delta) never completes', () async {
      final s = tusServer();
      final data = big(2 * chunk + 100 + delta);
      await expectLater(
        send(s, data, length: 2 * chunk + 100),
        throwsStateError,
      );
      expect(s.done, isNull);
    });
  }

  test('a file edited in place never completes', () async {
    final s = tusServer();
    await expectLater(
      send(s, big(2 * chunk + 1), unchanged: () async => false),
      throwsStateError,
    );
    expect(s.done, isNull);
  });

  test('connection errors are told from refusals', () {
    for (final e in [
      http.ClientException('x'),
      const SocketException('x'),
      TimeoutException('x'),
      LvApiException(502, ''),
      LvApiException(524, ''),
    ]) {
      expect(isConnectionError(e), isTrue, reason: '$e');
    }
    for (final e in [
      LvApiException(507, ''),
      LvApiException(401, ''),
      LvApiException(500, ''),
      const FileSystemException('x'),
      StateError('x'),
    ]) {
      expect(isConnectionError(e), isFalse, reason: '$e');
    }
  });
}

class _Tus {
  _Tus() {
    files = FilesApi(
      LvApiClient(
        baseUrl: 'http://fake.local',
        httpClient: MockClient.streaming((request, bodyStream) async {
          final bytes = await bodyStream.toBytes();
          final code = _handle(request, bytes);
          return http.StreamedResponse(
            Stream.value(utf8.encode(refusal)),
            code,
            headers: {'upload-offset': '${stored.length}', 'upload-key': ?key},
          );
        }),
      ),
    );
  }

  late final FilesApi files;
  final log = <String>[];
  String? key;
  var length = 0;
  final stored = BytesBuilder();
  Uint8List? done;
  var patches = 0;

  /// Which PATCHes (0-based) fail, and how.
  var dropPatch = <int>{}, loseAnswer = <int>{}, halfPatch = <int>{};
  int? forgetAt, refuse;
  var refusal = '';

  int _handle(http.BaseRequest r, Uint8List bytes) {
    if (!r.url.path.startsWith('/api/tus/')) {
      log.add('${r.method} ${r.url.path}');
      return 200;
    }
    log.add(r.method);
    switch (r.method) {
      case 'POST':
        key = r.headers['Upload-Key'];
        length = int.parse(r.headers['Upload-Length']!);
        stored.clear();
        return 201;
      case 'HEAD':
        if (key == null) return 404;
        return r.url.queryParameters['upload'] == key ? 200 : 423;
    }
    final n = patches++;
    if (n == forgetAt) {
      key = null;
      stored.clear();
    }
    if (key == null) return 404;
    if (r.url.queryParameters['upload'] != key) return 423;
    if (refuse != null) return refuse!;
    if (dropPatch.contains(n)) throw http.ClientException('dropped');
    if (int.parse(r.headers['Upload-Offset']!) != stored.length) return 409;
    expect(bytes.length, lessThanOrEqualTo(FilesApi.uploadChunk));
    if (halfPatch.contains(n)) {
      stored.add(bytes.sublist(0, bytes.length ~/ 2));
      throw http.ClientException('cut');
    }
    stored.add(bytes);
    if (stored.length == length) {
      done = stored.toBytes();
      key = null;
    } else if (loseAnswer.contains(n)) {
      throw http.ClientException('answer lost');
    }
    return 204;
  }
}
