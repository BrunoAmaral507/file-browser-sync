import 'package:flutter/material.dart';
import 'package:lv_ui/lv_ui.dart';

/// The desktop's theme is the shared [LvTheme] (packages/lv_ui) — the same
/// one the Android app uses. Kept as a name so the desktop's many
/// `AppTheme.radiusSmall`/`radiusLarge` uses stay as they are.
class AppTheme {
  AppTheme._();

  static const double radiusLarge = LvTheme.radiusLarge;
  static const double radiusSmall = LvTheme.radiusSmall;

  /// Every button and every single-line text field is this tall. Material's
  /// desktop density makes them 32 and 48, which looked broken side by side.
  static const double controlHeight = 40;

  static ThemeData light() => _controls(LvTheme.light());
  static ThemeData dark() => _controls(LvTheme.dark());

  static ThemeData _controls(ThemeData base) {
    // Standard density is what makes a Material button 40 px tall.
    const button = ButtonStyle(visualDensity: VisualDensity.standard);
    return base.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: base.filledButtonTheme.style!.merge(button),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: base.outlinedButtonTheme.style!.merge(button),
      ),
      textButtonTheme: TextButtonThemeData(
        style: base.textButtonTheme.style!.merge(button),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: base.segmentedButtonTheme.style!.merge(button),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(isDense: true),
    );
  }
}
