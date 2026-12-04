import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../autostart/autostart.dart';
import 'app_preferences.dart';

class AppPreferencesNotifier extends StateNotifier<AppPreferences> {
  AppPreferencesNotifier() : super(const AppPreferences()) {
    _ready = _init();
  }

  AppPreferencesStore? _store;
  late final Future<void> _ready;

  /// Done once preferences.json was read — main() waits for it so the
  /// first frame already has the saved theme and language (no flash).
  Future<void> get ready => _ready;

  Future<void> _init() async {
    final dir = await getApplicationSupportDirectory();
    final store = AppPreferencesStore(File('${dir.path}/preferences.json'));
    _store = store;
    state = await store.load();
  }

  /// 'background', 'quit', or null to ask again (Conta → Preferências).
  Future<void> setCloseAction(String? action) async {
    // Built directly: copyWith keeps the old value for a null.
    state = AppPreferences(
      notifyOnSyncError: state.notifyOnSyncError,
      backgroundHintShown: state.backgroundHintShown,
      closeAction: action,
      autostartDecided: state.autostartDecided,
      themeMode: state.themeMode,
      language: state.language,
    );
    await _store?.save(state);
  }

  /// 'system', 'light' or 'dark'.
  Future<void> setThemeMode(String mode) async {
    state = state.copyWith(themeMode: mode);
    await _store?.save(state);
  }

  /// 'pt', 'en', or null = follow the system.
  Future<void> setLanguage(String? language) async {
    state = state.withLanguage(language);
    await _store?.save(state);
  }

  /// Turns "Iniciar com o sistema" on the first time a session is active
  /// (never again after that: an "off" chosen in Conta stays off), unless the
  /// installer already asked — on Windows it does, and its answer wins. Only
  /// for a release build: a debug run would register its throwaway binary.
  Future<void> applyDefaultAutostart() async {
    await _ready;
    if (state.autostartDecided || !Autostart.isSupported || kDebugMode) return;
    try {
      // Where the installer asked (Windows), its answer wins: turning this on
      // anyway would undo a box the person deliberately left unchecked.
      if (Autostart.installerChoice() == false) {
        await setAutostartDecided();
        return;
      }
      if (!Autostart.isEnabled()) await Autostart.setEnabled(true);
    } catch (_) {
      return; // try again next start
    }
    await setAutostartDecided();
  }

  Future<void> setAutostartDecided() async {
    state = state.copyWith(autostartDecided: true);
    await _store?.save(state);
  }

  Future<void> setBackgroundHintShown() async {
    state = state.copyWith(backgroundHintShown: true);
    await _store?.save(state);
  }

  Future<void> setNotifyOnSyncError(bool value) async {
    state = state.copyWith(notifyOnSyncError: value);
    // _store may still be null for the brief window before _init's async
    // load finishes — extremely unlikely to matter in practice (the toggle
    // lives on a screen reached well after app start), but if it happens
    // the in-memory state is still correct, only the persisted write is
    // skipped for this one change.
    await _store?.save(state);
  }
}

final appPreferencesProvider =
    StateNotifierProvider<AppPreferencesNotifier, AppPreferences>(
      (ref) => AppPreferencesNotifier(),
    );
