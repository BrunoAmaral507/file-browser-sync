// The two decisions behind light/dark, with nothing around them: no DOM, no
// storage, no imports. utils/theme.ts does the wiring and index.html's inline
// script repeats this same table by hand, before the app exists — so the
// rules live somewhere they can be read and tested on their own.
//
// A preference is what the person chose ("" = Automático, "light", "dark");
// an effective theme is what gets painted ("light" or "dark").

/**
 * Reads back what was stored for this browser. "auto" is Automático;
 * anything else unrecognised — absent, junk, a value from an older version —
 * means nobody has signed in here, and [fallback] (the instance's own theme)
 * answers, which is what the sign-in screen should look like.
 */
export const parseStoredPreference = (
  saved: string | null,
  fallback: UserTheme
): UserTheme => {
  if (saved === "light" || saved === "dark") return saved;
  if (saved === "auto") return "";
  return fallback;
};

/** Which theme [pref] comes out as, given what the browser is asking for. */
export const resolveTheme = (
  pref: UserTheme,
  prefersDark: boolean
): UserTheme => (pref ? pref : prefersDark ? "dark" : "light");

/** What setTheme writes: "" has to be stored as something, not as absence. */
export const storedValueFor = (pref: UserTheme): string => pref || "auto";
