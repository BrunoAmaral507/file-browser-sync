import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/router.dart';

void main() {
  group('loginRedirect', () {
    test('sends a logged-out visitor anywhere else to /login', () {
      expect(
        loginRedirect(loggedIn: false, location: '/sincronizacao'),
        '/login',
      );
    });

    test('leaves a logged-out visitor already on /login alone', () {
      expect(loginRedirect(loggedIn: false, location: '/login'), isNull);
    });

    test('sends a logged-in visitor away from /login to Sincronização', () {
      expect(
        loginRedirect(loggedIn: true, location: '/login'),
        '/sincronizacao',
      );
    });

    test('leaves a logged-in visitor on a real route alone', () {
      expect(loginRedirect(loggedIn: true, location: '/atividade'), isNull);
    });

    // VULNERABLE regression this guards against: go_router can evaluate this
    // redirect against the bare "/" (the platform's own default route, not
    // one of this app's declared routes) rather than the configured
    // initialLocation — a logged-in session falling through with no
    // redirect here left go_router trying to match "/" itself and crashing
    // with GoException("no routes for location: /").
    test('sends a logged-in visitor at bare "/" to Sincronização', () {
      expect(loginRedirect(loggedIn: true, location: '/'), '/sincronizacao');
    });

    test('sends a logged-out visitor at bare "/" to /login', () {
      expect(loginRedirect(loggedIn: false, location: '/'), '/login');
    });
  });
}
