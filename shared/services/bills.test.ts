// shared/services/bills.test.ts — a bill with no table is takeaway on every page (isTakeaway; owner, 2026-12-01).
import { test } from "node:test";
import assert from "node:assert/strict";
import { isTakeaway, toBase } from "./bills.ts";

test("no table = takeaway, a table = not takeaway", () => {
  assert.equal(isTakeaway({ placeNumber: null }), true);    // a table bill with no table (a seat joined by link) included
  assert.equal(isTakeaway({ placeNumber: 1 }), false);
  assert.equal(isTakeaway({ placeNumber: 0 }), false);      // table 0 is a real table number, not "none"
});

test("toBase: whole-number arithmetic, half away from zero, never a float's answer", () => {
  assert.equal(toBase(3000, "1309.983333333333333", 2, 0), 39299);   // 39,299.49999…: a float can make it 39,300
  assert.equal(toBase(1, "0.5", 0, 0), 1);                            // a half goes up, as Postgres rounds numeric
  assert.equal(toBase(12, "1310", 0, 0), 15720);
  assert.equal(toBase(12, "1310.000000000000000", 0, 0), 15720);
  assert.equal(toBase(1500, "1", 0, 0), 1500);
  assert.equal(toBase(1, "abc", 0, 0), null, "a rate that is not a plain decimal");
  assert.equal(toBase(1, "1e3", 0, 0), null);
  assert.equal(toBase(1.5, "1", 0, 0), null, "an amount is a whole number of the smallest unit");
});
