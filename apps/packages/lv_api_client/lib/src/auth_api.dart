import 'api_client.dart';
import 'exceptions.dart';
import 'server_address.dart';

/// Wraps /api/login and /api/renew, which the backend answers with a bare
/// JWT (text/plain), not JSON — see LvApiClient.postText.
class AuthApi {
  AuthApi(this._client);

  final LvApiClient _client;

  /// Logs in and sets the client's token on success. Also wires up
  /// automatic renewal (see [renew]) so the session doesn't just silently
  /// 401 once the token expires.
  ///
  /// [remember] asks the server for a long-lived token (~30 days) instead
  /// of its normal short one (~2h, see server/http/auth.go's
  /// DefaultTokenExpirationTime) — callers that also persist the token to
  /// disk for a later restore() should pass the SAME value they used to
  /// decide whether to persist at all: a short-lived token still renews
  /// fine while the app stays open, but a restore() attempted after being
  /// closed longer than the short expiry would otherwise always fail (the
  /// token to renew would already be expired), silently defeating
  /// "remember me" for exactly the case it exists for.
  Future<String> login(
    String username,
    String password, {
    bool remember = false,
  }) async {
    final token = await _client.postText(
      '/api/login',
      body: {'username': username, 'password': password, 'remember': remember},
    );
    // A site that answers 200 with a page to anything is not our server.
    if (token.split('.').length != 3 || token.contains(RegExp(r'[\s<]'))) {
      throw LvApiException(404, 'the login answer is not a token');
    }
    _client.token = token;
    _client.onRenewNeeded = renew;
    return token;
  }

  /// Connects and logs in given whatever the user typed as a server
  /// address, shared by every client app (desktop, mobile) so the
  /// https-vs-http handling only needs fixing in one place.
  ///
  /// When the user gives no scheme, tries https first (the right default
  /// for a real self-hosted server) and falls back to http only on a
  /// CONNECTION-level failure — never on a credentials error, which means
  /// the scheme it tried was already correct. Without this, a local/dev
  /// server on plain http is unreachable unless the user knows to type
  /// "http://" explicitly, and the resulting TLS failure reads as a
  /// generic "can't connect" with no hint why.
  static Future<LvApiClient> connect({
    required String serverUrl,
    required String username,
    required String password,
    bool remember = false,
  }) async {
    final trimmed = _stripTrailingSlash(serverUrl.trim());
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final client = LvApiClient(baseUrl: trimmed);
      await AuthApi(client).login(username, password, remember: remember);
      return client;
    }

    final httpsClient = LvApiClient(baseUrl: 'https://$trimmed');
    try {
      await AuthApi(httpsClient).login(username, password, remember: remember);
      return httpsClient;
    } on LvApiException {
      rethrow; // reached the server; wrong scheme is not the problem.
    } catch (_) {
      httpsClient.close();
      // Off this network a failed https never falls back on its own: whoever
      // sits in between could block it and read the password over http
      // (2026-12-02). Typing "http://" is still possible, with a warning.
      if (!isLocalHost(hostOfTyped(trimmed))) rethrow;
    }

    final httpClient = LvApiClient(baseUrl: 'http://$trimmed');
    await AuthApi(httpClient).login(username, password, remember: remember);
    return httpClient;
  }

  static String _stripTrailingSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  /// Renews the current token. Called automatically by LvApiClient itself
  /// (see LvApiClient.onRenewNeeded / _maybeRenew) whenever the backend
  /// signals via the X-Renew-Token response header that a renewal is due —
  /// but exposed here too for a caller that wants to force one explicitly.
  Future<String> renew() async {
    final token = await _client.postText('/api/renew');
    _client.token = token;
    return token;
  }

  void logout() {
    _client.token = null;
  }
}
