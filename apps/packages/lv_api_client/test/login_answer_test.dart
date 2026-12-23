import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

void main() {
  test('a page answered with 200 is not a login', () async {
    var answer = '<html>Bem-vindo. Entre. Agora</html>';
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) async {
      await r.drain<void>();
      r.response.write(answer);
      await r.response.close();
    });
    Future<LvApiClient> connect() => AuthApi.connect(
      serverUrl: 'http://127.0.0.1:${server.port}',
      username: 'ana',
      password: 'x',
    );

    await expectLater(connect(), throwsA(isA<LvApiException>()));
    answer = 'aaa.bbb.ccc';
    expect((await connect()).token, answer);
  });
}
