import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'screens/account_screen.dart';
import 'screens/files_screen.dart';
import 'screens/local_folder_screen.dart';
import 'screens/login_screen.dart';
import 'screens/server_files_screen.dart';
import 'screens/sync_folders_screen.dart';
import 'screens/trash_screen.dart';
import 'session/session_provider.dart';

GoRouter buildRouter(WidgetRef ref) {
  return GoRouter(
    initialLocation: '/login',
    refreshListenable: _SessionListenable(ref),
    redirect: (context, state) {
      final loggedIn = ref.read(sessionProvider).isLoggedIn;
      final loggingIn = state.matchedLocation == '/login';
      if (!loggedIn && !loggingIn) return '/login';
      if (loggedIn && loggingIn) return '/arquivos';
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/arquivos',
        builder: (context, state) => const FilesScreen(),
        routes: [
          // Pushed, not a top-level destination: it is one folder of the
          // list above, and the Android back button returns to it.
          GoRoute(
            path: 'pasta/:id',
            builder: (context, state) =>
                LocalFolderScreen(folderId: state.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/servidor',
        builder: (context, state) => const ServerFilesScreen(),
      ),
      GoRoute(
        path: '/sincronizacao',
        builder: (context, state) => const SyncFoldersScreen(),
      ),
      GoRoute(
        path: '/conta',
        builder: (context, state) => const AccountScreen(),
      ),
      GoRoute(
        path: '/lixeira',
        builder: (context, state) => const TrashScreen(),
      ),
    ],
  );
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
