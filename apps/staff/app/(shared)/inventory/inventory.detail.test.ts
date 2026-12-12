// apps/staff/app/(shared)/inventory/inventory.detail.test.ts — the chosen product's part shows only the batches read for
// the product whose heading is shown, else its loading placeholders (owner, 2026-12-08). Why: the heading changed on the
// tap and the batches whenever an answer came; a slow answer for Rice, tapped just before Flour, showed Rice's batches
// under "Flour", and Stock out took from a Rice batch while the window said Flour.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { pickedGone } from "../../../../../shared/services/inventory.ts";

const RICE = 1, FLOUR = 2;

// that an answer shows only under its own product is the shared rule of every page: shared/ui/record.test.ts
test("the page reads its batches, errors and chosen batch only through useRecord, keyed by the product on screen", () => {
  const src = readFileSync(join(import.meta.dirname, "inventory.logic.ts"), "utf8");
  assert.match(src, /const record = useRecord\(picked, \(id\) => withTimeout\(db\.inventory\.product\(id, wantFor\(id\)\)\)\);/);
  assert.match(src, /const detail = record\.data;/);
  assert.match(src, /const batch = detail\?\.batches/);
});

// A product that left the list closes (owner, 2026-12-08). Why: Rice's last 3 kg taken out under "In stock" took it out of
// the list while it stayed open, so a phone showed "Pick a product" with no Back and a large screen an empty part.
test("the product open on the right closes once it is no longer in the list", () => {
  assert.equal(pickedGone(RICE, [{ id: FLOUR }]), true, "Rice left the In stock list: close it");
  assert.equal(pickedGone(RICE, []), true, "the list could not be read: close it");
  assert.equal(pickedGone(RICE, [{ id: RICE }, { id: FLOUR }]), false, "still listed: keep it open");
  assert.equal(pickedGone(RICE, null), false, "the list is still loading: decide nothing yet");
  assert.equal(pickedGone(null, [{ id: FLOUR }]), false, "nothing open");
});

test("the page closes a product that left the list, and reloads its batches before the list after a save", () => {
  const src = readFileSync(join(import.meta.dirname, "inventory.logic.ts"), "utf8");
  assert.match(src, /if \(pickedGone\(picked, rowsNow\)\) back\(\);/);
  // the list after the batches: a list that closes the product then drops that product's late answer
  assert.match(src, /await reloadDetail\(\); await load\(true\);/);
  assert.match(src, /void reloadDetail\(\); void load\(true\);/);
});
