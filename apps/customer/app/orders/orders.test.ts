// apps/customer/app/orders/orders.test.ts — Orders shows what still matters: a waiting order (cancellable), one refused in
// the last day with its reason, approved takeaways and deliveries until they are done; never a gift wish.
import { test } from "node:test";
import assert from "node:assert/strict";
import { itemsOf, pick } from "./orders.items.ts";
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
    { idBusiness: 1, id: 9, idReservation: 5, group: null, type: "delivery", status: "shipping", createdAt: "2026-11-27T19:00:00Z", total: 3000, lines: [line] },
    { idBusiness: 1, id: 8, idReservation: 4, group: null, type: "takeaway", status: "picked_up", createdAt: "2026-11-27T18:00:00Z", total: 3000, lines: [line] },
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

test("the open order stays the open one: approved, joined by a newer one, or done", () => {
  const w = (group: string, status: "pending" | "approved" | "rejected", at: string) => ({ idBusiness: 1, group, type: "takeaway" as const, lines: [line], status, rejectedReason: null,
    isGiftWish: false, createdAt: at, ids: [1], gifted: false, gifterTable: null });
  const tr = (group: string | null, at: string) => ({ idBusiness: 1, id: 3, idReservation: 7, group, type: "takeaway" as const, status: "preparing" as const, createdAt: at, total: 3000, lines: [line] });
  const open = itemsOf({ places: [place], waiting: [w("a", "pending", "2026-11-27T19:50:00Z")], tracking: [] }, NOW)[0].key;
  const later = w("b", "pending", "2026-11-27T19:55:00Z");
  // the place approves it, and she sent a second one meanwhile: what she has open is still her first, and it has no Cancel
  const now = itemsOf({ places: [place], waiting: [w("a", "approved", "2026-11-27T19:50:00Z"), later], tracking: [tr("a", "2026-11-27T19:56:00Z")] }, NOW);
  assert.deepEqual([pick(now, open)?.step, pick(now, open)?.cancel], [2, null]);
  // done: it is gone, and no other order takes its place under her finger
  assert.equal(pick(itemsOf({ places: [place], waiting: [later], tracking: [] }, NOW), open), null);
  assert.equal(pick(now, null)?.key, now[0].key, "nothing chosen yet: the newest");
  assert.equal(pick([], null), null);
  // the approval seen on one table before the other: one card, already approved
  const half = itemsOf({ places: [place], waiting: [w("a", "pending", "2026-11-27T19:50:00Z")], tracking: [tr("a", "2026-11-27T19:56:00Z")] }, NOW);
  assert.deepEqual(half.map((i) => [i.key, i.step]), [[open, 2]]);
  // refused in part: both parts show, each with its own key
  const part = itemsOf({ places: [place], waiting: [w("a", "rejected", "2026-11-27T19:50:00Z")], tracking: [tr("a", "2026-11-27T19:56:00Z")] }, NOW);
  assert.equal(new Set(part.map((i) => i.key)).size, 2);
  assert.equal(pick(part, open)?.ended, null);
});

test("cancelled, sent again and accepted again (ORDER SENT AGAIN RULE): the newest one shows, once", () => {
  const w = (status: "pending" | "approved" | "cancelled") => ({ idBusiness: 1, group: "a", type: "takeaway" as const, lines: [line], status, rejectedReason: null,
    isGiftWish: false, createdAt: "2026-11-27T19:50:00Z", ids: [1], gifted: false, gifterTable: null });
  const tr = (id: number, status: "preparing" | "cancelled") => ({ idBusiness: 1, id, idReservation: id, group: "a", type: "takeaway" as const, status,
    createdAt: "2026-11-27T19:55:00Z", total: 3000, lines: [line] });
  const show = (waiting: ReturnType<typeof w>, tracking: ReturnType<typeof tr>[]) => itemsOf({ places: [place], waiting: [waiting], tracking }, NOW).map((i) => [i.key, i.step, i.ended]);
  // she sent it again: it waits, and can be cancelled; the cancelled one is not in its place
  assert.deepEqual(show(w("pending"), [tr(3, "cancelled")]), [["wa", 0, null]]);
  // accepted again, on a new bill: one card, preparing
  assert.deepEqual(show(w("approved"), [tr(4, "preparing"), tr(3, "cancelled")]), [["wa", 2, null]]);
  assert.deepEqual(show(w("pending"), [tr(4, "preparing"), tr(3, "cancelled")]), [["wa", 2, null]], "the approval seen on one table before the other");
  // cancelled while the place was offline, not sent again: both parts as before, and it can still be sent again
  assert.ok(itemsOf({ places: [place], waiting: [w("cancelled")], tracking: [tr(3, "cancelled")] }, NOW).some((i) => i.restore));
});
