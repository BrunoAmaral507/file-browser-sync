/// Which language the shared wording (sync_copy.dart, friendly_error.dart)
/// speaks. Portuguese unless an app switches it: both apps follow their own
/// language setting, from the same `applyAppLocale` (apps/desktop and
/// apps/mobile, lib/src/l10n/l10n.dart) — on Android the WorkManager
/// isolate does it too, at the start of every pass.
enum LvCopyLanguage {
  pt,
  en;

  static LvCopyLanguage current = LvCopyLanguage.pt;

  /// Picks the text for the current language.
  static String pick(String pt, String en) =>
      current == LvCopyLanguage.en ? en : pt;
}
