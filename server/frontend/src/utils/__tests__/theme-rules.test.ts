import { describe, it, expect } from "vitest";
import {
  parseStoredPreference,
  resolveTheme,
  storedValueFor,
} from "@/utils/themeRules";

// The web had no theme of its own: the only value was the instance-wide one
// an admin sets, so nobody could choose light or dark for themselves the way
// the desktop app lets them. These cover the two decisions that answer it.

describe("resolveTheme", () => {
  it("an explicit choice ignores what the browser asks for", () => {
    expect(resolveTheme("dark", false)).toBe("dark");
    expect(resolveTheme("light", true)).toBe("light");
  });

  it('"" is Automático: it follows the browser, both ways', () => {
    expect(resolveTheme("", true)).toBe("dark");
    expect(resolveTheme("", false)).toBe("light");
  });
});

describe("parseStoredPreference", () => {
  it('reads "auto" back as Automático, not as the instance theme', () => {
    // The whole reason Automático is stored as "auto" instead of as an
    // absent key: absence means the instance's theme, and someone who chose
    // Automático would be painted with that before the app could correct it.
    expect(parseStoredPreference("auto", "dark")).toBe("");
  });

  it("reads an explicit choice back unchanged", () => {
    expect(parseStoredPreference("dark", "")).toBe("dark");
    expect(parseStoredPreference("light", "dark")).toBe("light");
  });

  it("nothing stored means nobody signed in here: the instance answers", () => {
    expect(parseStoredPreference(null, "dark")).toBe("dark");
    expect(parseStoredPreference(null, "")).toBe("");
  });

  it("junk is treated as nothing stored, never painted as-is", () => {
    expect(parseStoredPreference("DARK", "light")).toBe("light");
    expect(parseStoredPreference("", "light")).toBe("light");
    expect(parseStoredPreference("system", "light")).toBe("light");
  });
});

describe("storedValueFor", () => {
  it("round-trips every preference through storage", () => {
    for (const pref of ["", "light", "dark"] as UserTheme[]) {
      expect(parseStoredPreference(storedValueFor(pref), "dark")).toBe(pref);
    }
  });
});
