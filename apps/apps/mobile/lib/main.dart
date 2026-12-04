import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_ui/lv_ui.dart';
import 'package:workmanager/workmanager.dart';

import 'src/l10n/l10n.dart';
import 'src/preferences/preferences_provider.dart';
import 'src/router.dart';
import 'src/session/session_provider.dart';
import 'src/sync/background_sync.dart';

Future<void> main() async {
  // Workmanager().initialize() below talks to a platform channel, which
  // needs the services binding up first — runApp() would normally do this
  // itself, but that's too late here since this call happens before it.
  WidgetsFlutterBinding.ensureInitialized();

  // Registers the background isolate entry point WorkManager calls into —
  // required even though the actual periodic task is only scheduled after
  // a successful login (see SessionNotifier.login), because Android needs
  // this dispatcher wired up from app startup to be able to invoke it
  // later while the app isn't running.
  Workmanager().initialize(backgroundSyncCallbackDispatcher);

  // A copy cut by closing the app left the picker's copy of the file in the
  // cache (up to the file's size); nothing is being picked at start.
  unawaited(FilePicker.clearTemporaryFiles().catchError((_) => false));

  // Um container explícito (em vez de um ProviderScope simples) para
  // esperar as preferências antes do primeiro quadro — mesmo arranjo do
  // desktop. Sem isso o app abria claro/em português e trocava depois.
  final container = ProviderContainer();
  try {
    await container.read(appPreferencesProvider.notifier).ready;
  } catch (_) {
    // Diretório de suporte ilegível: padrões, como o AppPreferencesStore.
  }
  // Notificações e o texto compartilhado de sincronização também seguem o
  // idioma do app, fora de qualquer widget.
  container.listen<Locale>(
    appLocaleProvider,
    (_, locale) => applyAppLocale(locale),
    fireImmediately: true,
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const LeviaMobileApp(),
    ),
  );
}

class LeviaMobileApp extends ConsumerStatefulWidget {
  const LeviaMobileApp({super.key});

  @override
  ConsumerState<LeviaMobileApp> createState() => _LeviaMobileAppState();
}

class _LeviaMobileAppState extends ConsumerState<LeviaMobileApp> {
  late final _router = buildRouter(ref);

  @override
  void initState() {
    super.initState();
    // Reopen the saved session instead of asking for the password on
    // every start; the login screen shows "Abrindo sua sessão…" meanwhile.
    Future.microtask(() => ref.read(sessionProvider.notifier).restore());
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(
      appPreferencesProvider.select((p) => p.themeMode),
    );
    return MaterialApp.router(
      title: 'File Browser Sync',
      debugShowCheckedModeBanner: false,
      theme: LvTheme.light(),
      darkTheme: LvTheme.dark(),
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
    );
  }
}
