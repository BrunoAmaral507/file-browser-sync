#!/usr/bin/env node
// Gera tokens.css (Vue) e lv_tokens.g.dart (Flutter) a partir de design/tokens/tokens.json.
// Fonte única de verdade: nunca editar os arquivos gerados à mão.

import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, "..");

const tokens = JSON.parse(readFileSync(join(here, "tokens", "tokens.json"), "utf8"));

function toKebab(camel) {
  return camel.replace(/[A-Z]/g, (m) => "-" + m.toLowerCase());
}

function toHexColor(value) {
  // "#RRGGBB" -> "0xFFRRGGBB" (Flutter Color); valores rgba()/none ficam como comentário.
  const m = /^#([0-9a-fA-F]{6})$/.exec(value);
  if (!m) return null;
  return `0xFF${m[1].toUpperCase()}`;
}

// WCAG relative luminance (sRGB) — see https://www.w3.org/TR/WCAG21/#dfn-relative-luminance.
function relativeLuminance(hex) {
  const m = /^#([0-9a-fA-F]{6})$/.exec(hex);
  if (!m) return null;
  const channels = [0, 2, 4].map((i) => parseInt(m[1].slice(i, i + 2), 16) / 255);
  const linear = (c) => (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
  const [r, g, b] = channels.map(linear);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function contrastRatio(l1, l2) {
  const lighter = Math.max(l1, l2);
  const darker = Math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

// Picks black or white text, whichever contrasts better against `hex` — the
// "on*" color a Flutter ColorScheme needs alongside primary/secondary/
// tertiary/error/surface. ColorScheme.light()/.dark() default every on*
// color to a fixed value (white on light, near-black on dark) when it
// isn't passed explicitly — that only happens to look right because the
// current palette is dark enough; a lighter palette swapped in later
// (this whole file exists to make that swap a one-line edit) could make
// e.g. LeviaAppBar's white-on-primary text silently unreadable, with no
// compile error to catch it. Computing on* here instead means the theme
// stays correct automatically no matter what the palette becomes.
function onColorFor(hex) {
  const l = relativeLuminance(hex);
  if (l == null) return "Colors.white"; // não deveria ocorrer: só chamado com hex de tokens.json
  const withWhite = contrastRatio(l, 1);
  const withBlack = contrastRatio(l, 0);
  return withWhite >= withBlack ? "Colors.white" : "Colors.black";
}

// buildFilebrowserVariables regenerates frontend/src/css/_variables.css
// directly, in place, using the SAME variable names the app already defines
// and every component already consumes — not a new set of names. Reskinning
// by retinting existing tokens touches one file and is guaranteed to reach
// every component; introducing a parallel semantic-token vocabulary
// (--marca-superficie etc, kept here only as the source palette in
// tokens.json) would mean hunting down and rewriting every CSS/inline color
// reference across the whole app for a cosmetic-only change — out of
// proportion for a reskin. See docs/decisoes/reskin-web.md.
//
// Only variables that stand in for "brand identity" (accent color, page/card
// backgrounds, primary/muted text) are retinted. File-type icon colors
// (--icon-*), form-validation colors (--input-*) and alpha-based
// overlays/dividers are left exactly as upstream — they are functional, not
// branding, and changing them holds no design-system benefit while adding
// risk.
function buildFilebrowserVariables() {
  const L = tokens.light;
  const D = tokens.dark;
  // Manually darkened ~15% from L.alerta for the light theme's "-dark-red"
  // text variant, the same role --dark-red already played for --red
  // upstream. The dark theme needs the opposite adjustment (lighter, not
  // darker, for contrast against a dark card) — D.alerta is already that
  // lightened tone, reused as-is below instead of a second manual constant.
  const darkRed = "#8C3323";

  return `:root {
  --blue: ${L.marcaSuperficie};
  --dark-blue: ${L.marcaTexto};
  --red: ${L.alerta};
  --dark-red: ${darkRed};
  --moon-grey: ${L.fundo};
  /* Sync-state semantics only (status badges), mirroring the desktop app's
     colorScheme.secondary/tertiary in sync_status_icon.dart — never chrome. */
  --realce: ${L.realce};
  --destaque: ${L.destaque};

  --icon-red: #da4453;
  --icon-orange: #f47750;
  --icon-yellow: #fdbc4b;
  --icon-green: #2ecc71;
  --icon-blue: #1d99f3;
  --icon-violet: #9b59b6;

  --input-red: rgb(252, 208, 205);
  --input-green: rgb(201, 242, 218);

  --item-selected: white;

  --action: ${L.mudo};

  --background: ${L.fundo};
  --surfacePrimary: ${L.cartao};
  --surfaceSecondary: ${L.borda};
  --surfaceContainerLow: color-mix(in srgb, var(--surfacePrimary) 96.5%, var(--textSecondary) 3.5%);
  /* Content cards. Light: the 3.5% mix above sits almost exactly on the
     page background (#F5F6F7), so cards vanished; a white card with a hair
     border separates them. Dark already separates by tone. */
  --cardBackground: var(--surfacePrimary);
  --cardBorder: rgba(27, 34, 42, 0.08);
  --divider: rgba(0, 0, 0, 0.05);
  --iconPrimary: var(--icon-blue);
  --iconSecondary: rgb(255, 255, 255);
  --iconTertiary: rgb(204, 204, 204);
  --textPrimary: ${L.mudo};
  --textSecondary: ${L.texto};
  --hover: rgba(0, 0, 0, 0.1);
  --borderPrimary: rgba(0, 0, 0, 0.1);
  --borderSecondary: rgba(0, 0, 0, 0.2);
  --dividerPrimary: rgba(255, 255, 255, 0.4);
  --dividerSecondary: rgba(255, 255, 255, 0.9);
}

:root.dark {
  --blue: ${D.marcaSuperficie};
  --dark-blue: ${D.marcaTexto};
  --dark-red: ${D.alerta};
  --realce: ${D.realce};
  --destaque: ${D.destaque};

  --input-red: rgb(115, 48, 45);
  --input-green: rgb(20, 122, 65);

  --action: ${D.mudo};

  --background: ${D.fundo};
  --surfacePrimary: ${D.cartao};
  --surfaceSecondary: ${D.borda};
  --surfaceContainerLow: color-mix(in srgb, var(--surfacePrimary) 96.5%, var(--textSecondary) 3.5%);
  --cardBackground: var(--surfaceContainerLow);
  --cardBorder: transparent;
  --textPrimary: ${D.mudo};
  --textSecondary: ${D.texto};
  --divider: rgba(255, 255, 255, 0.12);
  --iconPrimary: rgb(255, 255, 255);
  --iconSecondary: rgb(255, 255, 255);
  --iconTertiary: rgb(255, 255, 255);
  --hover: rgba(255, 255, 255, 0.1);
  --borderPrimary: rgba(255, 255, 255, 0.05);
  --borderSecondary: rgba(255, 255, 255, 0.15);
  --dividerPrimary: rgba(30, 30, 30, 0.4);
  --dividerSecondary: rgba(30, 30, 30, 0.6);
}
`;
}

function buildDart() {
  const lines = [];
  lines.push("// GERADO por design/build-tokens.mjs a partir de design/tokens/tokens.json.");
  lines.push("// Não editar à mão.");
  lines.push("");
  lines.push("import 'package:flutter/material.dart';");
  lines.push("");
  lines.push("class LvTokens {");
  lines.push("  LvTokens._();");
  lines.push("");
  for (const tema of ["light", "dark"]) {
    const cls = tema === "light" ? "Light" : "Dark";
    for (const [key, value] of Object.entries(tokens[tema])) {
      const hex = toHexColor(value);
      if (!hex) continue; // valores rgba()/none não viram Color (uso pontual em CSS só)
      lines.push(`  static const Color ${key}${cls} = Color(${hex});`);
    }
  }
  lines.push("");
  const onLight = {
    Primary: onColorFor(tokens.light.marcaSuperficie),
    Secondary: onColorFor(tokens.light.realce),
    Tertiary: onColorFor(tokens.light.destaque),
    Error: onColorFor(tokens.light.alerta),
    Surface: onColorFor(tokens.light.cartao),
  };
  const onDark = {
    Primary: onColorFor(tokens.dark.marcaSuperficie),
    Secondary: onColorFor(tokens.dark.realce),
    Tertiary: onColorFor(tokens.dark.destaque),
    Error: onColorFor(tokens.dark.alerta),
    Surface: onColorFor(tokens.dark.cartao),
  };

  lines.push("  static ThemeData lightTheme() => ThemeData(");
  lines.push("        brightness: Brightness.light,");
  lines.push("        scaffoldBackgroundColor: fundoLight,");
  lines.push("        cardColor: cartaoLight,");
  lines.push("        colorScheme: ColorScheme.light(");
  lines.push("          primary: marcaSuperficieLight,");
  lines.push(`          onPrimary: ${onLight.Primary},`);
  lines.push("          secondary: realceLight,");
  lines.push(`          onSecondary: ${onLight.Secondary},`);
  lines.push("          tertiary: destaqueLight,");
  lines.push(`          onTertiary: ${onLight.Tertiary},`);
  lines.push("          error: alertaLight,");
  lines.push(`          onError: ${onLight.Error},`);
  lines.push("          surface: cartaoLight,");
  lines.push(`          onSurface: ${onLight.Surface},`);
  lines.push("        ),");
  lines.push("      );");
  lines.push("");
  lines.push("  static ThemeData darkTheme() => ThemeData(");
  lines.push("        brightness: Brightness.dark,");
  lines.push("        scaffoldBackgroundColor: fundoDark,");
  lines.push("        cardColor: cartaoDark,");
  lines.push("        colorScheme: ColorScheme.dark(");
  lines.push("          primary: marcaSuperficieDark,");
  lines.push(`          onPrimary: ${onDark.Primary},`);
  lines.push("          secondary: realceDark,");
  lines.push(`          onSecondary: ${onDark.Secondary},`);
  lines.push("          tertiary: destaqueDark,");
  lines.push(`          onTertiary: ${onDark.Tertiary},`);
  lines.push("          error: alertaDark,");
  lines.push(`          onError: ${onDark.Error},`);
  lines.push("          surface: cartaoDark,");
  lines.push(`          onSurface: ${onDark.Surface},`);
  lines.push("        ),");
  lines.push("      );");
  lines.push("}");
  lines.push("");
  return lines.join("\n");
}

const cssOut = join(root, "server", "frontend", "src", "css", "_variables.css");
const dartOut = join(root, "apps", "packages", "lv_ui", "lib", "src", "theme", "lv_tokens.g.dart");

mkdirSync(dirname(cssOut), { recursive: true });
mkdirSync(dirname(dartOut), { recursive: true });

writeFileSync(cssOut, buildFilebrowserVariables());
writeFileSync(dartOut, buildDart());

console.log(`_variables.css escrito em ${cssOut}`);
console.log(`lv_tokens.g.dart escrito em ${dartOut}`);
