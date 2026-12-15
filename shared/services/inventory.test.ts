// shared/services/inventory.test.ts — what the Inventory page decides by itself: when a product is Low. The table's sums,
// sorting, filters and counts are the database's (list_stock), tested in sql_test and supabase/inventory.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isLow } from "./inventory.ts";

test("Low is under a quarter of what the live batches held, and never for a product that is out", () => {
  assert.equal(isLow({ left: 20, share: 0.2 }), true);
  assert.equal(isLow({ left: 30, share: 0.3 }), false);
  assert.equal(isLow({ left: 0, share: 0 }), false);
});
