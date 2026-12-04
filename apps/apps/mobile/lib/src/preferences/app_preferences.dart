import 'dart:convert';
import 'dart:io';

/// O que a pessoa escolhe em Preferências. Mesma forma (e mesmo arquivo,
/// `preferences.json`) do desktop — `apps/desktop/lib/src/preferences/
/// app_preferences.dart` —, só com os dois campos que o Android tem.
class AppPreferences {
  const AppPreferences({this.themeMode = 'system', this.language});

  /// 'system' (segue o Android), 'light' ou 'dark'.
  final String themeMode;

  /// 'pt', 'en', ou null = o idioma do sistema (português quando não for
  /// nenhum dos dois).
  final String? language;

  AppPreferences copyWith({String? themeMode}) => AppPreferences(
    themeMode: themeMode ?? this.themeMode,
    language: language,
  );

  /// copyWith não consegue gravar um null; aqui null é uma escolha de
  /// verdade ("Automático").
  AppPreferences withLanguage(String? value) =>
      AppPreferences(themeMode: themeMode, language: value);

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode,
    'language': ?language,
  };

  factory AppPreferences.fromJson(Map<String, dynamic> json) => AppPreferences(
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

/// Lê/grava [AppPreferences] como JSON em [file]. Arquivo corrompido (ou
/// que ainda não existe) é tratado como "padrões", nunca como erro fatal —
/// mesmo padrão do SyncStateStore.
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

  /// Grava num temporário e renomeia, para uma queda no meio da escrita
  /// nunca deixar um arquivo de preferências pela metade.
  Future<void> save(AppPreferences prefs) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(prefs.toJson()));
    await tmp.rename(file.path);
  }
}
