// shared/services/inventory.test.ts — one product's line on the Inventory page, worked out from its live batches. The
// table's sorting, filters and counts are the database's (list_stock), tested on real rows in supabase/inventory.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isLow, summary } from "./inventory.ts";

const p = { id: 1, name: { en: "Chicken" }, section: null, unit: "kg" as const, isActive: true, left: 18.5 };

test("value is each live batch at its own cost; cost each is that value per unit left; the soonest expiry wins", () => {
  const x = summary(p, [{ quantity: 20, left: 12, expiry: "2026-11-28", costBase: 9000 }, { quantity: 25, left: 6.5, expiry: "2026-11-27", costBase: 8800 }], true);
  assert.deepEqual([x.value, x.costEach, x.expiry, x.batches], [165200, 8929.72973, "2026-11-27", 2]);   // 165,200 ÷ 18.5, to 6 decimals (UNIT COST RULE)
  assert.equal(x.share, 18.5 / 45);
});

test("money keeps 3 decimals, as list_stock rounds it: a $0.40 bag is $0.40, never $0 (MONEY IS A NUMBER RULE)", () => {
  const x = summary(p, [{ quantity: 10, left: 10, expiry: null, costBase: 0.4 }], true);
  assert.deepEqual([x.value, x.costEach], [4, 0.4]);
  const y = summary(p, [{ quantity: 3, left: 3, expiry: null, costBase: 0.333 }], true);
  assert.deepEqual([y.value, y.costEach], [0.999, 0.333]);
  const z = summary(p, [{ quantity: 3, left: 3, expiry: null, costBase: 3333.333 }, { quantity: 1, left: 1, expiry: null, costBase: 0.0005 }], true);
  assert.deepEqual([z.value, z.costEach], [10000, 2499.999875]);
  // 50,000 g of flour for $18: worth $18, $0.00036 a gram, never $0 (UNIT COST RULE, 0349)
  const f = summary(p, [{ quantity: 50000, left: 50000, expiry: null, costBase: 0.00036 }], true);
  assert.deepEqual([f.value, f.costEach], [18, 0.00036]);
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

test("what is expired is counted in the business's day: the expiry date itself is still good (EXPIRED STOCK RULE)", () => {
  const b = (left: number, expiry: string | null) => ({ quantity: left, left, expiry, costBase: 1 });
  const live = [b(5, "2026-12-14"), b(3, "2026-12-15"), b(12, "2027-01-31"), b(2, null)];
  assert.equal(summary(p, live, true, "2026-12-15").expired, 5);
  assert.equal(summary(p, live, true, "2026-12-16").expired, 8);
});
