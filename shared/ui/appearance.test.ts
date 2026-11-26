// shared/ui/appearance.test.ts — what an Appearance choice saves on the account, and the monogram letters.
import { test } from "node:test";
import assert from "node:assert/strict";
import { savedFields } from "./theme.ts";
import { initials } from "./monogram.ts";
import restaurant from "../../apps/staff/themes/restaurant/index.ts";

test("a theme saves its id and scheme; Automatic saves no theme and 'system'", () => {
  assert.deepEqual(savedFields(restaurant, "macbook-amber"), { theme_id: "macbook-amber", color_mode: "light" });
  assert.deepEqual(savedFields(restaurant, "macbook-space-gray"), { theme_id: "macbook-space-gray", color_mode: "dark" });
  assert.deepEqual(savedFields(restaurant, "automatic"), { theme_id: null, color_mode: "system" });
  assert.deepEqual(savedFields(restaurant, "gone-theme"), { theme_id: null, color_mode: "system" });
});
test("monogram letters, in any script", () => {
  assert.equal(initials("Riva Restaurant"), "RR");
  assert.equal(initials("riva"), "RI");
  assert.equal(initials("  مطعم ريفا "), "مر");
  assert.equal(initials(""), "");
});
