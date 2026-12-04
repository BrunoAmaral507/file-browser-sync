import 'package:flutter/material.dart';
import 'package:lv_ui/lv_ui.dart';

/// The desktop's theme is the shared [LvTheme] (packages/lv_ui) — the same
/// one the Android app uses. Kept as a name so the desktop's many
/// `AppTheme.radiusSmall`/`radiusLarge` uses stay as they are.
class AppTheme {
  AppTheme._();

  static const double radiusLarge = LvTheme.radiusLarge;
  static const double radiusSmall = LvTheme.radiusSmall;

  static ThemeData light() => LvTheme.light();
  static ThemeData dark() => LvTheme.dark();
}
