import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app_preferences.dart';

/// Onde o arquivo de preferências fica — também usado pelo isolate do
/// WorkManager, que não tem o provider (ver background_sync.dart).
Future<File> appPreferencesFile() async {
  final dir = await getApplicationSupportDirectory();
  return File('${dir.path}/preferences.json');
}

class AppPreferencesNotifier extends StateNotifier<AppPreferences> {
  AppPreferencesNotifier() : super(const AppPreferences()) {
    _ready = _init();
  }

  AppPreferencesStore? _store;
  late final Future<void> _ready;

  /// Pronto quando o preferences.json foi lido — o main() espera por ele
  /// para o primeiro quadro já sair com o tema e o idioma salvos.
  Future<void> get ready => _ready;

  Future<void> _init() async {
    final store = AppPreferencesStore(await appPreferencesFile());
    _store = store;
    state = await store.load();
  }

  /// 'system', 'light' ou 'dark'.
  Future<void> setThemeMode(String mode) async {
    state = state.copyWith(themeMode: mode);
    await _store?.save(state);
  }

  /// 'pt', 'en', ou null = segue o sistema.
  Future<void> setLanguage(String? language) async {
    state = state.withLanguage(language);
    await _store?.save(state);
  }
}

final appPreferencesProvider =
    StateNotifierProvider<AppPreferencesNotifier, AppPreferences>(
      (ref) => AppPreferencesNotifier(),
    );
