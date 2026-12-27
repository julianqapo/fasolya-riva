// shared/services/bills.test.ts — a bill with no table is takeaway on every page (isTakeaway; owner, 2026-12-01).
import { test } from "node:test";
import assert from "node:assert/strict";
import { coverIn, isTakeaway, lineAmount, sameCurrencyChange, toBase } from "./bills.ts";
import { fullLines } from "./supabase/bills.ts";

test("no table = takeaway, a table = not takeaway", () => {
  assert.equal(isTakeaway({ placeNumber: null }), true);    // a table bill with no table (a seat joined by link) included
  assert.equal(isTakeaway({ placeNumber: 1 }), false);
  assert.equal(isTakeaway({ placeNumber: 0 }), false);      // table 0 is a real table number, not "none"
});

test("toBase: whole-number arithmetic, 3 decimals, half away from zero, never a float's answer", () => {
  assert.equal(toBase(30, "1309.983333333333333"), 39299.5);          // 39,299.49999…, rounded at the 3rd decimal
  assert.equal(toBase(10.25, "1310"), 13427.5);
  assert.equal(toBase(0.001, "0.5"), 0.001);                          // a half goes up, as Postgres rounds numeric
  assert.equal(toBase(12, "1310"), 15720);
  assert.equal(toBase(12, "1310.000000000000000"), 15720);
  assert.equal(toBase(1500, "1"), 1500);
  assert.equal(toBase(1, "abc"), null, "a rate that is not a plain decimal");
  assert.equal(toBase(1, "1e3"), null);
  assert.equal(toBase(1.0005, "1"), null, "more than the 3 decimals the database keeps");
});

test("coverIn: the smallest amount in cents worth at least the target, at the owner's rate (CHANGE CURRENCY RULE)", () => {
  assert.equal(coverIn(5000, "1310"), 3.82, "$3.81 is worth only 4,991.1");
  assert.equal(coverIn(15000, "1310"), 11.46, "11.45 is 14,999.5");
  assert.equal(coverIn(2620, "1310"), 2, "exactly $2");
  assert.equal(coverIn(5000, "1"), 5000, "the base currency: the amount itself");
  assert.equal(coverIn(13.995, "1"), 13.995, "the base currency: 3 decimals kept exact");
  assert.equal(coverIn(10, "0.000763358778626"), 13100, "strong base (USD) -> weak currency (IQD): exact 13,100, not 13,099.35");
  assert.equal(coverIn(10, "0.000001"), 10000000, "strong base (USD) -> IRR: exact 10,000,000, not 9,999,500");
  assert.equal(coverIn(10, "0.333333333333333"), 30, "repeating 1/3 rate rounds cleanly to exact 30");
  assert.equal(coverIn(1.19, "0.729927007299270"), 1.63, "USD -> CAD (1.37): 1.63 already rounds to 1.190, not 1.64 (1.197)");
  assert.equal(coverIn(1.16, "0.272294077603812"), 4.26, "USD -> AED (3.6725): 4.26 already rounds to 1.160, not 4.27 (1.163)");
  assert.equal(coverIn(0.001, "1310"), 0.01, "never less than one cent");
  assert.equal(coverIn(5000, "bad"), null);
});

test("sameCurrencyChange: never negative on 3-decimal foreign cash payments", () => {
  assert.equal(sameCurrencyChange(11.455, 15000, "1310"), 0, "11.455 covers 15,000 IQD (15,006.05) while below 11.46");
  assert.equal(sameCurrencyChange(20, 15000, "1310"), 8.54, "$20 on 15,000 IQD gives $8.54 back");
  assert.equal(sameCurrencyChange(20000, 15000, "1"), 5000, "base currency change exact");
  assert.equal(sameCurrencyChange(10, 15000, "bad"), 0, "invalid rate yields 0");
});

test("lineAmount and fullLines match Postgres per-row ROUND(quantity * price_sell, 3) across split batches", () => {
  assert.equal(lineAmount(0.5, 1.005), 0.503);
  assert.equal(lineAmount(0.3, 1.005), 0.302, "half away from zero even when float 0.3 * 1.005 * 1000 is 301.49999...");
  const merged = fullLines([
    { id: 10, parent_order_id: null, quantity: "0.500", price_sell: "1.005" },
    { id: 11, parent_order_id: 10, quantity: "0.500", price_sell: "1.005" },
  ]);
  assert.equal(merged.length, 1);
  assert.equal(merged[0].quantity, 1);
  assert.equal(merged[0].line_total, 1.006, "sum of two rounded halves (0.503 + 0.503), matching reservation.total");
});
