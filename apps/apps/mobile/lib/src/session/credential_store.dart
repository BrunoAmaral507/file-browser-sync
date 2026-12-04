import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists login credentials encrypted at rest (Android Keystore-backed
/// EncryptedSharedPreferences) so the background sync isolate — which has
/// no access to the running app's in-memory session — can log in on its
/// own when WorkManager wakes it up. Same tradeoff apps like Nextcloud's
/// make: without this, "sync happens automatically" would only be true
/// while the app stays open, which defeats the point of a background task.
///
/// Saved on successful login, cleared on logout — see SessionNotifier.
class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _serverUrlKey = 'fbsync.serverUrl';
  static const _usernameKey = 'fbsync.username';
  static const _passwordKey = 'fbsync.password';

  Future<void> save({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    await _storage.write(key: _serverUrlKey, value: serverUrl);
    await _storage.write(key: _usernameKey, value: username);
    await _storage.write(key: _passwordKey, value: password);
  }

  Future<StoredCredentials?> load() async {
    final serverUrl = await _storage.read(key: _serverUrlKey);
    final username = await _storage.read(key: _usernameKey);
    final password = await _storage.read(key: _passwordKey);
    if (serverUrl == null || username == null || password == null) {
      return null;
    }
    return StoredCredentials(
      serverUrl: serverUrl,
      username: username,
      password: password,
    );
  }

  Future<void> clear() async {
    await _storage.delete(key: _serverUrlKey);
    await _storage.delete(key: _usernameKey);
    await _storage.delete(key: _passwordKey);
  }
}

class StoredCredentials {
  const StoredCredentials({
    required this.serverUrl,
    required this.username,
    required this.password,
  });

  final String serverUrl;
  final String username;
  final String password;
}
