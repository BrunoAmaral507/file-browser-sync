import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'screens/account_screen.dart';
import 'screens/activity_screen.dart';
import 'screens/login_screen.dart';
import 'screens/sync_conflicts_screen.dart';
import 'screens/sync_errors_screen.dart';
import 'screens/sync_folders_screen.dart';
import 'screens/sync_versions_screen.dart';
import 'screens/trash_screen.dart';
import 'session/session_provider.dart';

/// The app's root Navigator — lets widgets above MaterialApp (e.g.
/// BackgroundController) show a dialog.
final rootNavigatorKey = GlobalKey<NavigatorState>();

GoRouter buildRouter(WidgetRef ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/login',
    refreshListenable: _SessionListenable(ref),
    redirect: (context, state) => loginRedirect(
      loggedIn: ref.read(sessionProvider).isLoggedIn,
      location: state.matchedLocation,
    ),
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      // The three top-level tabs (AppShell) use pageBuilder + NoTransitionPage
      // rather than the plain `builder:` shorthand: go_router's default page
      // transition (a slide/fade) is right for drilling into a detail
      // screen, but for switching between sibling tabs of the SAME shell it
      // reads as "a whole new window opening" instead of a tab switch —
      // exactly the jarring effect reported when this still used `builder:`.
      GoRoute(
        path: '/sincronizacao',
        pageBuilder: (context, state) => NoTransitionPage(
          // ?nova=1: the "Sincronizar pasta" action used from another tab.
          child: SyncFoldersScreen(
            openNewFolder: state.uri.queryParameters['nova'] == '1',
          ),
        ),
        routes: [
          GoRoute(
            path: 'conflitos',
            // The folder itself is passed via `extra` rather than encoded
            // into the path — LvSyncFolder isn't (and doesn't need to be) a
            // routable resource of its own, this is just a sibling screen
            // reached only from a link in the folder list. Drilling into it
            // keeps the normal transition — it's a real "open a detail
            // view" navigation, not a tab switch.
            builder: (context, state) =>
                SyncConflictsScreen(folder: state.extra! as LvSyncFolder),
          ),
          GoRoute(
            path: 'versoes',
            // From a file's menu in the tree: (folder:, file:), opening
            // the list already filtered to that file.
            builder: (context, state) => switch (state.extra) {
              (folder: final LvSyncFolder folder, file: final String file) =>
                SyncVersionsScreen(folder: folder, initialQuery: file),
              final extra => SyncVersionsScreen(folder: extra! as LvSyncFolder),
            },
          ),
          GoRoute(
            path: 'erros',
            builder: (context, state) =>
                SyncErrorsScreen(folder: state.extra! as LvSyncFolder),
          ),
        ],
      ),
      GoRoute(
        path: '/atividade',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: ActivityScreen()),
      ),
      GoRoute(
        path: '/lixeira',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: TrashScreen()),
      ),
      GoRoute(
        path: '/conta',
        pageBuilder: (context, state) =>
            const NoTransitionPage(child: AccountScreen()),
      ),
    ],
  );
}

/// Decides where the router should redirect to (if anywhere), given the
/// current login state and location — extracted as a pure function so this
/// is unit-testable without spinning up a real GoRouter.
///
/// VULNERABLE regression this guards against: go_router's own initial route
/// resolution isn't always seeded from `initialLocation` (see buildRouter
/// above) — notably when `refreshListenable` fires very early (e.g. a
/// persisted-login restore() resolving before the first frame), it can
/// re-evaluate this redirect against the platform's own default route ("/",
/// from PlatformDispatcher.defaultRouteName), which matches none of this
/// app's routes and crashed with GoException("no routes for location: /")
/// once a real, restored session made `loggedIn` true before that
/// re-evaluation. Treating bare "/" the same as "/login" here (redirect to
/// Sincronização once logged in) closes that gap regardless of why "/" was
/// reached.
String? loginRedirect({required bool loggedIn, required String location}) {
  final loggingIn = location == '/login';
  final atRoot = location == '/';
  if (!loggedIn && !loggingIn) return '/login';
  if (loggedIn && (loggingIn || atRoot)) return '/sincronizacao';
  return null;
}

/// Bridges Riverpod's sessionProvider to go_router's Listenable-based
/// refresh mechanism, so login/logout re-evaluates the redirect above
/// without the caller needing to trigger navigation manually.
class _SessionListenable extends ChangeNotifier {
  _SessionListenable(this._ref) {
    _ref.listen(sessionProvider, (previous, next) {
      if (previous?.isLoggedIn != next.isLoggedIn) notifyListeners();
    });
  }

  final WidgetRef _ref;
}
