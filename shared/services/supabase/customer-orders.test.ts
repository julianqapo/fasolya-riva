// shared/services/supabase/customer-orders.test.ts — list_my_orders as the customer app reads it: a wish says whether it
// was gifted and from which table (0152, GIFT WISH RULE step 4), so the Gifts card says "Table 4 gave it" and offers no
// Cancel. Why: before, a gifted wish still showed "You wish for…" with Cancel, which the database then refused.
import { test } from "node:test";
import assert from "node:assert/strict";
import { myOrdersFrom } from "./customer.ts";

const line = { id_business: 45, order_group: "g", id: 3026, quantity: 1, status: "pending", rejected_reason: null, is_gift_wish: true,
  product: { en: "Cola can" }, price_shown: 150, note: null, order_type: "on_site", created_at: "2026-11-29T02:24:26Z" };

test("a gifted wish says so, with the giver's table", () => {
  const w = myOrdersFrom({ waiting: [{ ...line, gifted: true, gifter_table: 4 }] }).waiting[0];
  assert.equal(w.gifted, true);
  assert.equal(w.gifterTable, "4");
});
test("a gifted wish whose giver's bill has no table: gifted, no table", () => {
  const w = myOrdersFrom({ waiting: [{ ...line, gifted: true, gifter_table: null }] }).waiting[0];
  assert.equal(w.gifted, true);
  assert.equal(w.gifterTable, null);
});
test("a wish nobody gave yet, and an answer from before 0152 with neither field", () => {
  assert.equal(myOrdersFrom({ waiting: [{ ...line, gifted: false, gifter_table: null }] }).waiting[0].gifted, false);
  const old = myOrdersFrom({ waiting: [line] }).waiting[0];
  assert.equal(old.gifted, false);
  assert.equal(old.gifterTable, null);
});
