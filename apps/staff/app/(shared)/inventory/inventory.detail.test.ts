// apps/staff/app/(shared)/inventory/inventory.detail.test.ts — the chosen product's part shows only the batches read for
// the product whose heading is shown, else its loading placeholders (owner, 2026-12-08). Why: the heading changed on the
// tap and the batches whenever an answer came; a slow answer for Rice, tapped just before Flour, showed Rice's batches
// under "Flour", and Stock out took from a Rice batch while the window said Flour.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { forProduct } from "../../../../../shared/services/inventory.ts";

const RICE = 1, FLOUR = 2;
const answerFor = (id: number) => ({ id, detail: null, error: null });

test("an answer for the product tapped before is never shown under the new heading", () => {
  assert.equal(forProduct(answerFor(RICE), FLOUR), null, "Rice's late answer under Flour shows loading");
  assert.equal(forProduct(answerFor(RICE), null), null, "nothing picked: nothing shown");
  assert.equal(forProduct(null, FLOUR), null, "no answer yet: loading");
});

test("the picked product's own answer is shown", () => {
  const flour = answerFor(FLOUR);
  assert.equal(forProduct(flour, FLOUR), flour);
});

test("the page reads its batches, errors and chosen batch only through forProduct", () => {
  const src = readFileSync(join(import.meta.dirname, "inventory.logic.ts"), "utf8");
  assert.match(src, /const mine = forProduct\(answer, picked\);/);
  assert.match(src, /const detail = mine\?\.detail \?\? null;/);
  assert.match(src, /const detailError = mine\?\.error \?\? null;/);
  // the stored answer always names the product it was read for
  for (const m of src.matchAll(/setAnswer\(\{[^}]*/g)) assert.match(m[0], /^setAnswer\(\{ id,/, m[0]);
});
