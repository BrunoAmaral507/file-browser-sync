// 2026-12-01: a piece of a 700 MB upload hung with no error, and every
// retry hung again for 5 minutes — half an hour stopped at 290 MB.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

void main() {
  test('a piece that never gets an answer is cut, and sent again on a new '
      'connection', () async {
    LvApiClient.tusStall = const Duration(seconds: 1);
    FilesApi.uploadRetries = List.filled(3, Duration.zero);
    final server = await HttpServer.bind('127.0.0.1', 0);
    var offset = -1, patches = 0;
    final closed = Completer<void>();
    server.listen((r) async {
      final body = await r.fold<int>(0, (n, p) => n + p.length);
      switch (r.method) {
        case 'HEAD':
          r.response.statusCode = offset < 0 ? 404 : 200;
          r.response.headers
            ..set('upload-key', 'k')
            ..set('upload-offset', '$offset');
        case 'POST':
          offset = 0;
          r.response.statusCode = 201;
        case 'PATCH':
          if (++patches == 1) {
            // Read it all, as Cloudflare does, and say nothing.
            final socket = await r.response.detachSocket(writeHeaders: false);
            socket.listen(
              (_) {},
              onDone: closed.complete,
              onError: (Object _) => closed.complete(),
            );
            return;
          }
          offset += body;
          r.response.statusCode = 204;
          r.response.headers.set('upload-offset', '$offset');
      }
      await r.response.close();
    });
    addTearDown(() => server.close(force: true));

    final n = FilesApi.uploadChunk + 1000;
    final data = Uint8List(n);
    final client = LvApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
    final watch = Stopwatch()..start();
    await FilesApi(client).uploadFile(
      '/a.bin',
      length: n,
      key: 'k',
      open: (start) => Stream.value(Uint8List.sublistView(data, start)),
    );
    expect(offset, n);
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    // The hung request's connection was closed, not left open.
    await closed.future.timeout(const Duration(seconds: 5));
    client.close();
  });
}
