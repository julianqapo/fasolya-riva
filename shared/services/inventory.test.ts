// shared/services/inventory.test.ts — one product's line on the Inventory page, worked out from its live batches. The
// table's sorting, filters and counts are the database's (list_stock), tested on real rows in supabase/inventory.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isLow, summary } from "./inventory.ts";

const p = { id: 1, name: { en: "Chicken" }, section: null, unit: "kg" as const, isActive: true, left: 18.5 };

test("value is each live batch at its own cost; cost each is that value per unit left; the soonest expiry wins", () => {
  const x = summary(p, [{ quantity: 20, left: 12, expiry: "2026-11-28", costBase: 9000 }, { quantity: 25, left: 6.5, expiry: "2026-11-27", costBase: 8800 }], true);
  assert.deepEqual([x.value, x.costEach, x.expiry, x.batches], [165200, 8930, "2026-11-27", 2]);
  assert.equal(x.share, 18.5 / 45);
});

test("a login that may not see costs gets no cost each and no value; no live batch is an empty bar", () => {
  const x = summary(p, [{ quantity: 10, left: 1, expiry: null, costBase: null }], false);
  assert.deepEqual([x.value, x.costEach], [null, null]);
  assert.equal(summary({ ...p, left: 0 }, [], true).share, 0);
});

test("Low is under a quarter of what the live batches held, and never for a product that is out", () => {
  assert.equal(isLow(summary(p, [{ quantity: 100, left: 20, expiry: null, costBase: 1 }], true)), true);
  assert.equal(isLow(summary(p, [{ quantity: 100, left: 30, expiry: null, costBase: 1 }], true)), false);
  assert.equal(isLow(summary({ ...p, left: 0 }, [], true)), false);
});
