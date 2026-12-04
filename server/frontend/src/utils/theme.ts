import {
  parseStoredPreference,
  resolveTheme,
  storedValueFor,
} from "./themeRules";
import "ace-builds";
import { themesByName } from "ace-builds/src-noconflict/ext-themelist";

// Two different things, deliberately kept apart:
//
//  * the PREFERENCE — "" (Automático), "light" or "dark" — which is what the
//    person chose and what is stored on their account;
//  * the EFFECTIVE theme — "light" or "dark" — which is what is painted.
//
// They used to be the same value, read back off the <html> class. That made
// "Automático" unrecoverable: once resolved to "dark" it was indistinguishable
// from having picked dark, so nothing could follow the system afterwards.
const KEY = "fbs.theme";

/**
 * The instance's own theme (settings.Branding.Theme), read straight off the
 * injected globals instead of through utils/constants: that module reads
 * `window` the moment it is imported, and this one is now in the auth
 * store's import graph, which tests load outside a browser.
 */
const instanceTheme = (): UserTheme => {
  try {
    return (window.FileBrowser?.Theme as UserTheme) || "";
  } catch {
    return "";
  }
};

const storedPreference = (): UserTheme => {
  try {
    return parseStoredPreference(localStorage.getItem(KEY), instanceTheme());
  } catch {
    // Blocked site data: the instance's theme, then.
    return instanceTheme();
  }
};

const prefersDark = () =>
  window.matchMedia("(prefers-color-scheme: dark)").matches;

// Not computed at module load: this module is imported outside a browser by
// tests, and touching window/localStorage there would break the import.
let preference: UserTheme | null = null;
let mediaQuery: MediaQueryList | null = null;

const onMediaChange = () => paint(resolveTheme("", prefersDark()));

/** The light/dark the browser is asking for, right now. */
export const getMediaPreference = (): UserTheme =>
  resolveTheme("", prefersDark());

/** The theme actually on screen — what colour-dependent code should read. */
export const getTheme = (): UserTheme =>
  document.documentElement.classList.contains("dark") ? "dark" : "light";

/** The choice behind it, including "" for Automático. */
export const getThemePreference = (): UserTheme =>
  preference ?? (preference = storedPreference());

// toggle(), not className = …: the root's class list belongs to the page, and
// assigning it wholesale would quietly drop anything else put there.
const paint = (effective: UserTheme) =>
  document.documentElement.classList.toggle("dark", effective === "dark");

/**
 * Applies [pref] and keeps it applied: on "" the page follows the browser
 * from now on, including a system that flips to dark while this page is
 * open — which a one-off read never noticed.
 */
export const applyTheme = (pref: UserTheme) => {
  preference = pref || "";
  if (!preference) {
    mediaQuery ??= window.matchMedia("(prefers-color-scheme: dark)");
    mediaQuery.addEventListener("change", onMediaChange);
  } else {
    mediaQuery?.removeEventListener("change", onMediaChange);
  }
  paint(resolveTheme(preference, prefersDark()));
};

/**
 * Applies and remembers it in this browser. The copy is not the source of
 * truth — the account is — it exists so index.html can paint the right theme
 * before the app boots, instead of flashing white at someone using dark.
 *
 * Automático is stored as "auto", not as an absent key: absent means "nobody
 * has signed in here", which index.html answers with the instance's own
 * theme. Erasing the key would send someone who picked Automático to that
 * instead, then correct it on boot — the very flash this avoids.
 */
export const setTheme = (pref: UserTheme) => {
  applyTheme(pref);
  try {
    localStorage.setItem(KEY, storedValueFor(pref));
  } catch {
    // Private window, blocked site data: it still applies for this visit.
  }
};

/** Forgets this browser's copy — on sign-out, with no account behind it. */
export const forgetTheme = () => {
  try {
    localStorage.removeItem(KEY);
  } catch {
    // Nothing was stored anyway.
  }
};

export const getEditorTheme = (themeName: string) => {
  if (!themeName.startsWith("ace/theme/")) {
    themeName = `ace/theme/${themeName}`;
  }
  const themeKey = themeName.replace("ace/theme/", "");
  if (themesByName[themeKey] !== undefined) {
    return themeName;
  } else if (getTheme() === "dark") {
    return "ace/theme/twilight";
  } else {
    return "ace/theme/chrome";
  }
};
