import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the current session's server URL, username and auth token
/// encrypted at rest, so the desktop app can restore a logged-in session on
/// its next launch instead of asking for the password every single time —
/// see SessionNotifier's constructor/_restore(). Saved on successful
/// login/renewal, cleared on logout.
///
/// Stores the JWT, not the password (unlike the mobile app's
/// CredentialStore, which needs the password for a background isolate to
/// log in on its own): the desktop app only ever needs a session while a
/// foreground UI is open, so there's no case for keeping a longer-lived
/// secret than the token the server already issues and can revoke/expire.
class TokenStore {
  TokenStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _serverUrlKey = 'fbsync.serverUrl';
  static const _usernameKey = 'fbsync.username';
  static const _tokenKey = 'fbsync.token';
  static const _clearedKey = 'fbsync.cleared';

  Future<void> save({
    required String serverUrl,
    required String username,
    required String token,
  }) async {
    await _storage.write(key: _serverUrlKey, value: serverUrl);
    await _storage.write(key: _usernameKey, value: username);
    await _storage.write(key: _tokenKey, value: token);
  }

  Future<StoredSession?> load() async {
    final serverUrl = await _storage.read(key: _serverUrlKey);
    final username = await _storage.read(key: _usernameKey);
    final token = await _storage.read(key: _tokenKey);
    if (serverUrl == null || username == null || token == null) {
      return null;
    }
    return StoredSession(
      serverUrl: serverUrl,
      username: username,
      token: token,
    );
  }

  /// Leaves [_clearedKey] behind on purpose: on Linux the plugin copies a
  /// session saved by an older build (under its old, wrong keyring schema —
  /// see pubspec.yaml) into an EMPTY store on the next read. A logout that
  /// emptied the store would bring that old session back and log the user
  /// in again by itself; the marker keeps the store from ever being empty.
  Future<void> clear() async {
    await _storage.write(key: _clearedKey, value: '1');
    await _storage.delete(key: _serverUrlKey);
    await _storage.delete(key: _usernameKey);
    await _storage.delete(key: _tokenKey);
  }
}

class StoredSession {
  const StoredSession({
    required this.serverUrl,
    required this.username,
    required this.token,
  });

  final String serverUrl;
  final String username;
  final String token;
}
