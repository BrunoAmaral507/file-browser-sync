// GERADO por design/build-tokens.mjs a partir de design/tokens/tokens.json.
// Não editar à mão.

import 'package:flutter/material.dart';

class LvTokens {
  LvTokens._();

  static const Color marcaSuperficieLight = Color(0xFF3D5A73);
  static const Color marcaProfundaLight = Color(0xFF16222C);
  static const Color marcaTextoLight = Color(0xFF2E4A61);
  static const Color realceLight = Color(0xFF2F6B5D);
  static const Color destaqueLight = Color(0xFF8C661F);
  static const Color fundoLight = Color(0xFFF5F6F7);
  static const Color textoLight = Color(0xFF1B222A);
  static const Color cartaoLight = Color(0xFFFFFFFF);
  static const Color bordaLight = Color(0xFFE2E5E9);
  static const Color mudoLight = Color(0xFF586470);
  static const Color alertaLight = Color(0xFFB3402E);
  static const Color marcaSuperficieDark = Color(0xFF4A6C88);
  static const Color marcaProfundaDark = Color(0xFF1D2731);
  static const Color marcaTextoDark = Color(0xFF8FA9BD);
  static const Color realceDark = Color(0xFF6FA593);
  static const Color destaqueDark = Color(0xFFC9A15E);
  static const Color fundoDark = Color(0xFF131A20);
  static const Color textoDark = Color(0xFFE7EBEE);
  static const Color cartaoDark = Color(0xFF1A2229);
  static const Color bordaDark = Color(0xFF2A333C);
  static const Color mudoDark = Color(0xFF9AA5B1);
  static const Color alertaDark = Color(0xFFD98F82);

  static ThemeData lightTheme() => ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: fundoLight,
        cardColor: cartaoLight,
        colorScheme: ColorScheme.light(
          primary: marcaSuperficieLight,
          onPrimary: Colors.white,
          secondary: realceLight,
          onSecondary: Colors.white,
          tertiary: destaqueLight,
          onTertiary: Colors.white,
          error: alertaLight,
          onError: Colors.white,
          surface: cartaoLight,
          onSurface: Colors.black,
        ),
      );

  static ThemeData darkTheme() => ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: fundoDark,
        cardColor: cartaoDark,
        colorScheme: ColorScheme.dark(
          primary: marcaSuperficieDark,
          onPrimary: Colors.white,
          secondary: realceDark,
          onSecondary: Colors.black,
          tertiary: destaqueDark,
          onTertiary: Colors.black,
          error: alertaDark,
          onError: Colors.black,
          surface: cartaoDark,
          onSurface: Colors.white,
        ),
      );
}
