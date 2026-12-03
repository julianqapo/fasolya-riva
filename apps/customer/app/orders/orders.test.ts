// apps/customer/app/orders/orders.test.ts — Orders shows what still matters: a waiting order (cancellable), one refused in
// the last day with its reason, approved takeaways and deliveries until they are done; never a gift wish.
import { test } from "node:test";
import assert from "node:assert/strict";
import { itemsOf } from "./orders.items.ts";
import type { MyOrders } from "../../../../shared/services/customer.ts";

const NOW = Date.parse("2026-11-27T20:00:00Z");
const place = { id: 1, slug: "riva", name: "Riva", currency: { code: "IQD", symbol: "IQD", decimals: 0 } };
const line = { product: null, quantity: 2, price: 1500 };

test("waiting, refused today, and on its way show; old, finished and wishes do not", () => {
  const m: MyOrders = { places: [place], waiting: [
    { idBusiness: 1, group: "a", type: "takeaway", lines: [line], status: "pending", rejectedReason: null, isGiftWish: false, createdAt: "2026-11-27T19:50:00Z", ids: [1], gifted: false, gifterTable: null },
    { idBusiness: 1, group: "z", type: "takeaway", lines: [line], status: "cancelled", rejectedReason: null, isGiftWish: false, createdAt: "2026-11-27T19:40:00Z", ids: [9], gifted: false, gifterTable: null },
    { idBusiness: 1, group: "b", type: "takeaway", lines: [line], status: "rejected", rejectedReason: "Closed early", isGiftWish: false, createdAt: "2026-11-27T10:00:00Z", ids: [2], gifted: false, gifterTable: null },
    { idBusiness: 1, group: "c", type: "takeaway", lines: [line], status: "rejected", rejectedReason: null, isGiftWish: false, createdAt: "2026-11-25T10:00:00Z", ids: [3], gifted: false, gifterTable: null },
    { idBusiness: 1, group: "d", type: "on_site", lines: [line], status: "pending", rejectedReason: null, isGiftWish: true, createdAt: "2026-11-27T19:00:00Z", ids: [4], gifted: false, gifterTable: null },
  ], tracking: [
    { idBusiness: 1, id: 9, idReservation: 5, type: "delivery", status: "shipping", createdAt: "2026-11-27T19:00:00Z", total: 3000, lines: [line] },
    { idBusiness: 1, id: 8, idReservation: 4, type: "takeaway", status: "picked_up", createdAt: "2026-11-27T18:00:00Z", total: 3000, lines: [line] },
  ] };
  const items = itemsOf(m, NOW);
  assert.deepEqual(items.map((i) => i.key), ["wa", "wz", "t9", "wb"]);
  assert.ok(items[0].cancel, "a waiting order can be cancelled");
  assert.equal(items[0].restore, null);
  assert.deepEqual(items[1].restore, { idBusiness: 1, group: "z" }, "a cancelled order can be sent again by the customer");
  assert.equal(items[1].cancel, null);
  assert.equal(items[1].ended, "cancelled");
  assert.equal(items[1].shipping, false);
  assert.equal(items[2].step, 3);
  assert.ok(items[2].shipping);
  assert.equal(items[2].restore, null);
  assert.equal(items[3].ended, "rejected");
  assert.equal(items[3].restore, null, "a refused order cannot be sent again");
  assert.equal(items[3].reason, "Closed early");
  assert.equal(items[0].total, 3000);
});
