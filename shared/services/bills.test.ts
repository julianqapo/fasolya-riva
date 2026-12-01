// shared/services/bills.test.ts — a bill with no table is takeaway on every page (isTakeaway; owner, 2026-12-01).
import { test } from "node:test";
import assert from "node:assert/strict";
import { isTakeaway } from "./bills.ts";

test("no table = takeaway, a table = not takeaway", () => {
  assert.equal(isTakeaway({ placeNumber: null }), true);    // a table bill with no table (a seat joined by link) included
  assert.equal(isTakeaway({ placeNumber: 1 }), false);
  assert.equal(isTakeaway({ placeNumber: 0 }), false);      // table 0 is a real table number, not "none"
});
