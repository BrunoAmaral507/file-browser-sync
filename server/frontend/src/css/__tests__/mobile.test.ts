import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

const mobileCss = readFileSync(resolve(__dirname, "../mobile.css"), "utf8");

const normalizedCss = mobileCss.replace(/\s+/g, " ");

describe("mobile file listing styles", () => {
  // On phones a row's size and date move under the name instead of being
  // hidden (only a folder's size, a dash, goes). The "display: none" these
  // used to have was dead code -- a later rule in the same file overrode it
  // -- and this test was asserting the dead rule. The header still hides
  // its "Tamanho" column, since the rows no longer have one.
  it("shows a row's size and date under the name, and hides the header's size column", () => {
    expect(normalizedCss).toContain(
      "#listing.list .item:not(.header) .size, #listing.list .item:not(.header) .modified { display: inline;"
    );
    expect(normalizedCss).not.toMatch(
      /#listing\.list \.item:not\(\.header\) \.(size|modified) \{ display: none;/
    );
    expect(normalizedCss).toContain(
      "#listing.list .item.header .size { display: none;"
    );
  });

  // The size and date moved under the name on phones and took the muted
  // grey with them -- including on a selected row, which is filled with
  // --blue and sets its own text color. "33 B · há um dia" turned
  // dark-on-dark and vanished; listing.css had already fixed the same thing
  // for .name.
  it("leaves a selected row's size and date in the row's own color", () => {
    expect(normalizedCss).toContain(
      '#listing.list .item:not(.header):not([aria-selected="true"]) .size,'
    );
    expect(normalizedCss).not.toMatch(
      /#listing\.list \.item:not\(\.header\) \.(size|modified)[^{]*\{[^}]*color: var\(--textPrimary\)/
    );
  });
});
