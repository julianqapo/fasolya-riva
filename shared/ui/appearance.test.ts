// shared/ui/appearance.test.ts — what an Appearance choice saves on the account, and the monogram letters.
import { test } from "node:test";
import assert from "node:assert/strict";
import { savedMode, choiceFor } from "./theme.ts";
import { initials } from "./monogram.ts";
import restaurant from "../../apps/staff/themes/restaurant/index.ts";

test("a theme saves its scheme; Automatic, or a theme this app lacks, saves 'system'", () => {
  assert.equal(savedMode(restaurant, "light"), "light");
  assert.equal(savedMode(restaurant, "dark"), "dark");
  assert.equal(savedMode(restaurant, "automatic"), "system");
  assert.equal(savedMode(restaurant, "gone-theme"), "system");
});
test("a saved color_mode comes back as the same choice", () => {
  for (const c of ["light", "dark", "automatic"]) assert.equal(choiceFor(restaurant, savedMode(restaurant, c)), c);
});
test("monogram letters, in any script", () => {
  assert.equal(initials("Riva Restaurant"), "RR");
  assert.equal(initials("riva"), "RI");
  assert.equal(initials("  مطعم ريفا "), "مر");
  assert.equal(initials(""), "");
});
