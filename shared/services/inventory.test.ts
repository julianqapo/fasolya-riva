// shared/services/inventory.test.ts — what the Inventory page decides by itself: when a product is Low. The table's sums,
// sorting, filters and counts are the database's (list_stock), tested in sql_test and supabase/inventory.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isLow } from "./inventory.ts";

test("Low is at or below the number set for it, also when none is left; none set is never Low (LOW STOCK RULE)", () => {
  assert.equal(isLow({ left: 5, lowLimit: 5 }), true);
  assert.equal(isLow({ left: 0, lowLimit: 5 }), true);
  assert.equal(isLow({ left: 5.1, lowLimit: 5 }), false);
  assert.equal(isLow({ left: 1, lowLimit: null }), false);
});
