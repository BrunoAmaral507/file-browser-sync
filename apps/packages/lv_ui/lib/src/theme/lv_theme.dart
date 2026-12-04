import 'package:flutter/material.dart';

import 'lv_tokens.g.dart';

/// The complete theme for both apps (desktop and Android): the generated
/// palette ([LvTokens], from design/tokens/tokens.json) plus every colour
/// role Material would otherwise take from its own baseline, the two radii
/// (4 and 8 px) and flat surfaces — docs/DESIGN.md's "one identity, three
/// screens". It used to live in the desktop app only; the Android app ran on
/// the bare palette (pill buttons, 28 px dialogs, black dividers).
class LvTheme {
  LvTheme._();

  static const double radiusLarge = 8;
  static const double radiusSmall = 4;

  /// For what is typed or read as code — ignore rules, IDs, file
  /// contents. The one place the UI leaves Roboto.
  static const String monoFamily = 'monospace';

  static ThemeData light() => _apply(LvTokens.lightTheme());
  static ThemeData dark() => _apply(LvTokens.darkTheme());

  static ThemeData _apply(ThemeData base) {
    // LvTokens.lightTheme()/darkTheme() only ever set primary/secondary/
    // tertiary/error/surface (+ their "on*" pairs) explicitly — every other
    // ColorScheme role (outlineVariant, onSurfaceVariant, surfaceContainer*,
    // errorContainer...) is whatever Flutter's ColorScheme.light()/.dark()
    // constructor defaults to when a role isn't passed, which is a FIXED
    // Material 3 baseline color, never derived from our actual palette. On
    // this theme's dark variant in particular that produced near-invisible
    // icons/dividers (a baseline "onSurfaceVariant" close in luminance to
    // this theme's actual background). Deriving every one of those roles
    // from our own explicit colors instead guarantees they always contrast
    // correctly against OUR surface/background, regardless of palette.
    final baseColorScheme = base.colorScheme;
    final isDark = base.brightness == Brightness.dark;
    final colorScheme = baseColorScheme.copyWith(
      // The brand SURFACE color (filled buttons, the avatar, the login
      // backdrop) stays what the tokens call primary...
      primaryContainer: baseColorScheme.primary,
      onPrimaryContainer: baseColorScheme.onPrimary,
      // ...but Material also paints text buttons, outlined buttons, icons
      // and the tab indicator with `primary`. In the dark theme that surface
      // tone (#4A6C88) measured 2.6–2.9:1 on the cards — below WCAG for text
      // and for UI parts alike. The tokens already define the brand's TEXT
      // tone for dark backgrounds (marcaTextoDark, ~6:1), so foregrounds use
      // that. The light theme's primary already reads at 7:1 and stays.
      primary: isDark ? LvTokens.marcaTextoDark : baseColorScheme.primary,
      onPrimary: isDark ? LvTokens.fundoDark : baseColorScheme.onPrimary,
      // The tokens' own muted tone (was derived by lerp, off the single
      // source of the palette).
      onSurfaceVariant: isDark ? LvTokens.mudoDark : LvTokens.mudoLight,
      // Field and outlined-control borders. The faint divider tone below
      // (outlineVariant) measured 1.4–1.6:1 as a text-field border — under
      // the 3:1 a control's edge needs; this muted mix reads ~3.2–3.8:1.
      outline: Color.lerp(
        isDark ? LvTokens.mudoDark : LvTokens.mudoLight,
        baseColorScheme.surface,
        // 0.3 read 3.5–3.9:1 on flat edges but 2.4:1 on a 1 px border that
        // lands on a fractional pixel (antialiased); 0.15 keeps margin.
        0.15,
      ),
      outlineVariant: Color.lerp(
        baseColorScheme.onSurface,
        baseColorScheme.surface,
        0.85,
      ),
      surfaceContainerLow: Color.lerp(
        baseColorScheme.surface,
        baseColorScheme.onSurface,
        0.035,
      ),
      surfaceContainerHighest: Color.lerp(
        baseColorScheme.surface,
        baseColorScheme.onSurface,
        0.07,
      ),
      errorContainer: Color.lerp(
        baseColorScheme.error,
        baseColorScheme.surface,
        0.88,
      ),
      // Darkening the error tone works on the light container but sank to
      // 3.4:1 on the dark one; there the error tone itself reads at ~6:1.
      onErrorContainer: isDark
          ? baseColorScheme.error
          : Color.lerp(baseColorScheme.error, Colors.black, 0.2),
    );
    final fieldShape = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radiusSmall),
      borderSide: BorderSide(color: colorScheme.outline),
    );

    return base.copyWith(
      colorScheme: colorScheme,
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
      ),
      // Deliberately NOT filled: a gray fill behind every field read as
      // muddy on the login screen's white card — plain outlined fields
      // (just the shape/radius made consistent) kept the cleaner look.
      inputDecorationTheme: InputDecorationTheme(
        border: fieldShape,
        enabledBorder: fieldShape,
        focusedBorder: fieldShape.copyWith(
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colorScheme.primaryContainer,
          foregroundColor: colorScheme.onPrimaryContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      // Material's segmented button is a pill (stadium); everything else
      // here is a 4 px rectangle, so the two choices looked like they came
      // from another app.
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSmall),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: colorScheme.outlineVariant),
      // Flat like the rest (docs/DESIGN.md: depth from tone, never shadow).
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        backgroundColor: colorScheme.primaryContainer,
        foregroundColor: colorScheme.onPrimaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLarge),
        ),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSmall),
        ),
        behavior: SnackBarBehavior.floating,
        // Material 3 paints a snackbar action with inversePrimary, which in
        // this dark scheme came out white on the white snackbar — the
        // "Desfazer" was there but invisible. The brand tone that reads on
        // the snackbar's own (inverse) surface instead.
        actionTextColor: isDark
            ? LvTokens.marcaSuperficieLight
            : LvTokens.marcaTextoDark,
      ),
      // Material 3 answers a hover on a Switch with a round overlay that
      // spills past the control (first a loud one, reported "grosseiro";
      // then a faint grey halo, reported as reaching beyond the switch).
      // Hover now only lightens the thumb itself; a soft overlay remains
      // for keyboard focus, which has to be visible.
      switchTheme: SwitchThemeData(
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused) &&
              !states.contains(WidgetState.hovered)) {
            return colorScheme.primary.withValues(alpha: 0.10);
          }
          return Colors.transparent;
        }),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled) ||
              !states.contains(WidgetState.hovered)) {
            return null; // Material's own colours
          }
          final base = states.contains(WidgetState.selected)
              ? colorScheme.onPrimary
              : colorScheme.outline;
          return Color.lerp(base, colorScheme.onSurface, 0.3);
        }),
        // Material 3 grows the thumb from 16 to 24 px when the switch turns
        // on; with an (empty) icon it keeps one size in both states, so on
        // and off differ by position and colour only.
        thumbIcon: const WidgetStatePropertyAll(Icon(null)),
      ),
    );
  }
}
