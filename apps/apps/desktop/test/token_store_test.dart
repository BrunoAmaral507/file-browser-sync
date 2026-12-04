import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/session/token_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('save then load returns the session', () async {
    final store = TokenStore();
    await store.save(serverUrl: 'http://s', username: 'u', token: 't');

    final saved = await store.load();
    expect(saved?.serverUrl, 'http://s');
    expect(saved?.username, 'u');
    expect(saved?.token, 't');
  });

  test('clear forgets the session but never leaves the store empty', () async {
    final store = TokenStore();
    await store.save(serverUrl: 'http://s', username: 'u', token: 't');

    await store.clear();

    expect(await store.load(), isNull);
    // An empty store is what makes the Linux plugin pull an older build's
    // session forward again — a logout must not look like a fresh profile.
    expect(await const FlutterSecureStorage().readAll(), isNotEmpty);
  });

  test('logging in again after a logout works', () async {
    final store = TokenStore();
    await store.clear();
    await store.save(serverUrl: 'http://s', username: 'u', token: 't2');

    expect((await store.load())?.token, 't2');
  });
}
