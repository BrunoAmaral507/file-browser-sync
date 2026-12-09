import { expect, it } from "vitest";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

const listingCss = readFileSync(resolve(__dirname, "../listing.css"), "utf8");
const normalizedCss = listingCss.replace(/\s+/g, " ");

// A folder's size renders as "—" (ListingItem.vue), a placeholder for the
// list view's "Tamanho" column. The mosaic has no columns, so the dash became
// a line of its own between the name and the date — on a phone, half the
// height of the row. Found at 360px on the first real server, with a user
// whose view mode was mosaic: every phone rule in the project is written for
// "#listing.list" (mobile.css), so none of them applied to that user.
it("the mosaic leaves no stray dash where a folder has no size", () => {
  expect(normalizedCss).toContain(
    "#listing.mosaic .item .size--none { display: none;"
  );
});

// On a phone :hover and :focus-within stay on the last item touched, and an
// empty selection circle stayed on a folder after deselecting it.
it("the selection circle shows on hover only where there is a mouse", () => {
  expect(normalizedCss).toMatch(
    /@media \(hover: hover\) \{ #listing \.item:hover \.item-check \{ opacity: 1;/
  );
  expect(normalizedCss).not.toContain(":focus-within .item-check");
});
