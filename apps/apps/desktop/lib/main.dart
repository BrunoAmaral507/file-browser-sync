import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/desktop/background_controller.dart';
import 'src/l10n/l10n.dart';
import 'src/notifications/sync_error_notifications.dart';
import 'src/notifications/trash_quota_notice.dart';
import 'src/notifications/share_notice.dart';
import 'src/preferences/preferences_provider.dart';
import 'src/router.dart';
import 'src/session/legacy_support_dir.dart';
import 'src/session/session_provider.dart';
import 'src/theme/app_theme.dart';
import 'src/update/app_update.dart';

Future<void> main() async {
  // restore() below reads from flutter_secure_storage, a MethodChannel
  // plugin — needs the platform binding up first, which runApp() normally
  // does on its own, but that's too late here since restore() is kicked
  // off before it. Safe to call early: idempotent, and runApp() calling it
  // again afterward is a no-op.
  WidgetsFlutterBinding.ensureInitialized();

  // An explicit container (instead of a plain ProviderScope) so the signal
  // handlers below can reach sessionProvider directly — Process.start
  // doesn't tie the local Syncthing subprocess's lifetime to this one's, so
  // without this, closing the app any way other than the in-app "Sair"
  // button (Ctrl+C, window manager close, `kill`) leaks it running forever.
  // Before ANYTHING reads the support directory: a pre-rename install kept
  // its Syncthing identity, folder list and settings under the old
  // application ID, which this build does not look at. Without this the
  // folders that sync here show up under "Outros aparelhos" and the app
  // pairs again as a new device. Must come first — preferences are read on
  // the next line and the session right after.
  final adopted = await adoptLegacySupportDir();
  if (adopted.isNotEmpty) {
    debugPrint(
      'adopted from the pre-rename support dir: ${adopted.join(', ')}',
    );
  }

  final container = ProviderContainer();
  _stopSyncOnTermination(container);
  // The saved theme and language, before the first frame — a local file
  // read, milliseconds; without it the window opened light/Portuguese and
  // switched a moment later.
  try {
    await container.read(appPreferencesProvider.notifier).ready;
  } catch (_) {
    // Unreadable support dir: defaults, as AppPreferencesStore already does.
  }
  // Notifications, the tray menu and the shared sync wording follow the
  // app's language too, outside any widget.
  container.listen<Locale>(
    appLocaleProvider,
    (_, locale) => applyAppLocale(locale),
    fireImmediately: true,
  );
  // Fire-and-forget: LoginScreen shows a spinner (SessionState.isRestoring)
  // until this resolves, so the app doesn't need to block startup on it.
  container.read(sessionProvider.notifier).restore();
  // First signed-in start: "Iniciar com o sistema" on by default.
  container.listen<bool>(sessionProvider.select((s) => s.client != null), (
    _,
    loggedIn,
  ) {
    if (loggedIn) {
      container.read(appPreferencesProvider.notifier).applyDefaultAutostart();
      // "Nova versão disponível": at login, then every hour.
      container.read(appUpdateProvider.notifier).start();
    }
  });

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const LeviaDesktopApp(),
    ),
  );
}

void _stopSyncOnTermination(
  ProviderContainer container, {
  void Function(int) exitProcess = exit,
}) {
  // SIGINT: Ctrl+C in a terminal. SIGTERM: the normal "please exit" signal
  // most window managers/session managers send on Linux; not delivered for
  // every possible way a window can close, but covers the common ones a
  // clean app should handle instead of leaking a subprocess.
  ProcessSignal.sigint.watch().listen(
    (_) => shutdownSyncOnSignal(container, exitProcess),
  );
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen(
      (_) => shutdownSyncOnSignal(container, exitProcess),
    );
  }
}

/// Extracted so a test can call it directly instead of sending this process
/// a real OS signal (which would just as easily kill the test runner).
Future<void> shutdownSyncOnSignal(
  ProviderContainer container,
  void Function(int) exitProcess,
) => endProcess(
  () => container.read(sessionProvider).syncCoordinator?.dispose(),
  exitProcess: exitProcess,
);

class LeviaDesktopApp extends ConsumerStatefulWidget {
  const LeviaDesktopApp({super.key});

  @override
  ConsumerState<LeviaDesktopApp> createState() => _LeviaDesktopAppState();
}

class _LeviaDesktopAppState extends ConsumerState<LeviaDesktopApp> {
  // Built once in initState, not in build(): buildRouter(ref) creates both a
  // GoRouter and its own _SessionListenable (which itself subscribes to
  // sessionProvider) — a ConsumerWidget's build() re-running for any reason
  // other than this widget's own state (an ancestor rebuild, a hot reload)
  // used to create a brand new one every time, leaking the previous
  // _SessionListenable's subscription and resetting go_router's navigation
  // history back to initialLocation. Harmless today only because nothing in
  // this build() currently triggers a rebuild on its own.
  late final _router = buildRouter(ref);

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(
      appPreferencesProvider.select((p) => p.themeMode),
    );
    return BackgroundController(
      child: SyncErrorNotifications(
        child: TrashQuotaNotices(
          child: ShareNotices(
            child: MaterialApp.router(
              title: 'File Browser Sync',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: switch (themeMode) {
                'light' => ThemeMode.light,
                'dark' => ThemeMode.dark,
                _ => ThemeMode.system,
              },
              locale: ref.watch(appLocaleProvider),
              supportedLocales: appLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              routerConfig: _router,
              // +20% on every bit of text app-wide, per direct feedback — scaling
              // via MediaQuery's textScaler (not individual TextStyle sizes in
              // AppTheme) so it applies uniformly to this app's own widgets AND
              // any Material default text style, with one single knob to tune.
              // On top of the system's own text size, never instead of it: a
              // fixed 1.2 used to drop whatever scale the user set in the OS.
              builder: (context, child) {
                final system = MediaQuery.textScalerOf(context).scale(14) / 14;
                return MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(system * 1.2)),
                  child: child!,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
