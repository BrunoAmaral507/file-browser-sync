import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

// Regression: the backend (server/http/auth.go's withUser) has always
// flagged an about-to-expire or stale token via an X-Renew-Token: true
// response header on every authenticated call — but nothing in this client
// ever read that header or called /api/renew on its own. A session just
// silently 401ed once its 2h token expired, with no attempt at renewal
// despite the backend explicitly supporting one for exactly this purpose.
void main() {
  test('a response flagging X-Renew-Token triggers onRenewNeeded', () async {
    var renewCalls = 0;
    final mockClient = MockClient(
      (request) async =>
          http.Response('{}', 200, headers: {'x-renew-token': 'true'}),
    );
    final client =
        LvApiClient(baseUrl: 'http://fake.local', httpClient: mockClient)
          ..onRenewNeeded = () async {
            renewCalls++;
          };

    await client.getJson('/api/foo');

    expect(
      renewCalls,
      1,
      reason:
          'VULNERABLE: backend signaled a renewal was due via '
          'X-Renew-Token but nothing acted on it — the session will '
          'just silently 401 once the token actually expires',
    );
  });

  test(
    'a response without X-Renew-Token never triggers onRenewNeeded',
    () async {
      var renewCalls = 0;
      final mockClient = MockClient(
        (request) async => http.Response('{}', 200),
      );
      final client =
          LvApiClient(baseUrl: 'http://fake.local', httpClient: mockClient)
            ..onRenewNeeded = () async {
              renewCalls++;
            };

      await client.getJson('/api/foo');

      expect(renewCalls, 0);
    },
  );

  test('a renewal already in flight is not started again by a second flagged response', () async {
    var renewCalls = 0;
    final renewGate = Completer<void>();
    final mockClient = MockClient(
      (request) async =>
          http.Response('{}', 200, headers: {'x-renew-token': 'true'}),
    );
    final client =
        LvApiClient(baseUrl: 'http://fake.local', httpClient: mockClient)
          ..onRenewNeeded = () async {
            renewCalls++;
            await renewGate.future;
          };

    // Both requests come back flagged before the first renewal finishes.
    final first = client.getJson('/api/foo');
    final second = client.getJson('/api/bar');
    await Future.wait([first, second]);

    expect(
      renewCalls,
      1,
      reason:
          'two concurrent flagged responses should share one in-flight '
          'renewal, not each kick off their own /api/renew call',
    );
    renewGate.complete();
  });
}
