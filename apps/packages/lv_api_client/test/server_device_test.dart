import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

// The app derived the sync address from the host typed to reach the API,
// which is wrong whenever something in front of the API speaks HTTP and
// nothing else: behind Cloudflare's proxy that name resolves to Cloudflare,
// which carries no sync traffic, so the device dialled a host that never
// answers — and with global discovery and the public relays off, the two
// sides never found each other, with nothing on screen to say so. The
// server now says where to dial; this is the client honouring it.
// Found deploying to a real server behind Cloudflare, 2026-11-27.
SyncApi _api(String body) => SyncApi(
  LvApiClient(
    baseUrl: 'https://fbsync.exemplo.br',
    httpClient: MockClient((_) async => http.Response(body, 200)),
  ),
);

void main() {
  test('the address the server reports is the one dialled', () async {
    final device = await _api(
      '{"deviceId":"AAAA","syncPort":22000,'
      '"syncAddress":"tcp://direto.exemplo.br:22000"}',
    ).serverDevice();

    expect(device.syncAddress, 'tcp://direto.exemplo.br:22000');
    expect(device.deviceId, 'AAAA');
  });

  test('without one, the API host and port are paired as before', () async {
    final device = await _api(
      '{"deviceId":"AAAA","syncPort":22000,"syncAddress":""}',
    ).serverDevice();

    expect(device.syncAddress, 'tcp://fbsync.exemplo.br:22000');
  });

  test('a server too old to report the field still works', () async {
    final device = await _api(
      '{"deviceId":"AAAA","syncPort":22000}',
    ).serverDevice();

    expect(device.syncAddress, 'tcp://fbsync.exemplo.br:22000');
  });
}
