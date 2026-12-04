import 'dart:convert';
import 'dart:io';

/// App-level preferences that don't have another natural source of truth —
/// unlike "iniciar com o sistema" (see linux_autostart.dart), whose truth is
/// just whether an autostart file exists on disk, "notificar em erro de
/// sincronização" is a pure user choice that has to be persisted somewhere.
class AppPreferences {
  // On by default: a sync app that fails quietly in the background breaks
  // the one promise the product makes — never hide a problem that can
  // cost files. A saved "off" is respected.
  const AppPreferences({
    this.notifyOnSyncError = true,
    this.backgroundHintShown = false,
    this.closeAction,
    this.autostartDecided = false,
    this.themeMode = 'system',
    this.language,
  });

  final bool notifyOnSyncError;

  /// Whether the user was already told, once, that closing the window
  /// keeps syncing in the background (see BackgroundController).
  final bool backgroundHintShown;

  /// What the close button does where there is no tray icon to come back
  /// from: 'background' or 'quit', remembered from the first-close
  /// question; null = ask.
  final String? closeAction;

  /// Whether "Iniciar com o sistema" was already set once — on by default
  /// at the first signed-in start (a sync app that stops at every reboot
  /// breaks its own promise), then whatever the person chose in Conta.
  final bool autostartDecided;

  /// 'system' (follow the OS), 'light' or 'dark' — Conta → Preferências.
  final String themeMode;

  /// 'pt', 'en', or null = the system's language (Portuguese when the
  /// system's isn't one of those).
  final String? language;

  AppPreferences copyWith({
    bool? notifyOnSyncError,
    bool? backgroundHintShown,
    String? closeAction,
    bool? autostartDecided,
    String? themeMode,
  }) => AppPreferences(
    notifyOnSyncError: notifyOnSyncError ?? this.notifyOnSyncError,
    backgroundHintShown: backgroundHintShown ?? this.backgroundHintShown,
    closeAction: closeAction ?? this.closeAction,
    autostartDecided: autostartDecided ?? this.autostartDecided,
    themeMode: themeMode ?? this.themeMode,
    language: language,
  );

  /// copyWith can't set a null; null is a real choice here ("Automático").
  AppPreferences withLanguage(String? value) => AppPreferences(
    notifyOnSyncError: notifyOnSyncError,
    backgroundHintShown: backgroundHintShown,
    closeAction: closeAction,
    autostartDecided: autostartDecided,
    themeMode: themeMode,
    language: value,
  );

  Map<String, dynamic> toJson() => {
    'notifyOnSyncError': notifyOnSyncError,
    'backgroundHintShown': backgroundHintShown,
    'closeAction': ?closeAction,
    'autostartDecided': autostartDecided,
    'themeMode': themeMode,
    'language': ?language,
  };

  factory AppPreferences.fromJson(Map<String, dynamic> json) => AppPreferences(
    notifyOnSyncError: json['notifyOnSyncError'] as bool? ?? true,
    backgroundHintShown: json['backgroundHintShown'] as bool? ?? false,
    closeAction: json['closeAction'] as String?,
    autostartDecided: json['autostartDecided'] as bool? ?? false,
    themeMode: switch (json['themeMode']) {
      'light' => 'light',
      'dark' => 'dark',
      _ => 'system',
    },
    language: switch (json['language']) {
      'pt' => 'pt',
      'en' => 'en',
      _ => null,
    },
  );
}

/// Reads/writes [AppPreferences] as JSON at [file]. Corruption (or the file
/// simply not existing yet) is treated as "defaults", never a fatal error —
/// same pattern as mobile's SyncStateStore.
class AppPreferencesStore {
  AppPreferencesStore(this.file);

  final File file;

  Future<AppPreferences> load() async {
    if (!file.existsSync()) return const AppPreferences();
    try {
      final json = jsonDecode(await file.readAsString());
      return AppPreferences.fromJson(json as Map<String, dynamic>);
    } catch (_) {
      return const AppPreferences();
    }
  }

  /// Writes via a temp file + rename so a crash mid-write can never leave a
  /// half-written, unparseable preferences file behind.
  Future<void> save(AppPreferences prefs) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(prefs.toJson()));
    await tmp.rename(file.path);
  }
}
