// shared/services/bills.test.ts — a bill with no table is takeaway on every page (isTakeaway; owner, 2026-12-01).
import { test } from "node:test";
import assert from "node:assert/strict";
import { isTakeaway, toBase } from "./bills.ts";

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
