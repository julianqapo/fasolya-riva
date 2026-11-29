// shared/services/supabase/online-orders.test.ts — the cloud Online orders service reads the waiting orders the way the
// GIFT WISH RULE says: a wish shows only once someone gifted it, as a gift (who gave it, from which table), with no
// 30-minute clock. A fake client answers the queries and records the filters; the column names themselves are checked
// against sql/tables by contract.test.ts. Why: before this, every gift was left out, so no gift could ever be approved.
import { test } from "node:test";
import assert from "node:assert/strict";
import { supabaseOnlineOrders } from "./online-orders.ts";

const pending = [
  { id: 1, order_group: "g-order", order_type: "takeaway", quantity: 1, price_shown: 500, note: null, delivery_phone: null,
    delivery_address: null, created_at: "2026-11-29T02:00:00Z", id_customer: "sara", product: { name: { en: "Tea" } }, bill: null,
    is_gift_wish: false, id_customer_gifter: null, gifter_bill: null, id_reservation: null, id_reservation_gifter: null },
  { id: 2, order_group: "g-gift", order_type: "on_site", quantity: 1, price_shown: 150, note: null, delivery_phone: null,
    delivery_address: null, created_at: "2026-11-29T02:24:26Z", id_customer: "yahoo", product: { name: { en: "Cola can" } },
    bill: { place: { number: 1 } }, is_gift_wish: true, id_customer_gifter: "julian", gifter_bill: { place: { number: 4 } },
    id_reservation: 1164, id_reservation_gifter: 1161 },
];
const names = [{ id: "sara", nickname: "Sara" }, { id: "yahoo", nickname: "Yahoo" }, { id: "julian", nickname: "Julian" }];

function fake() {
  const filters: string[] = [];
  const asked: string[][] = [];
  const query = (table: string) => {
    const reply = table === "currency" ? { data: { code: "CAD", decimal_places: 2 }, error: null }
      : table === "customer" ? { data: names, error: null } : { data: pending, error: null };
    const q = {
      select: () => q, order: () => q,
      eq: (c: string, v: unknown) => { filters.push(`${c}=${v}`); return q; },
      or: (f: string) => { filters.push(`or(${f})`); return q; },
      in: (_c: string, ids: string[]) => { asked.push(ids); return q; },
      maybeSingle: () => Promise.resolve(reply),
      then: (ok: (r: typeof reply) => unknown) => Promise.resolve(reply).then(ok),
    };
    return q;
  };
  return { filters, asked, db: supabaseOnlineOrders({ from: query } as never, () => {}) };
}

test("a gifted wish waits for staff as a gift: who gave it, their table, no 30-minute clock", async () => {
  const { db } = fake();
  const gift = (await db.listWaiting()).orders.find((o) => o.orderGroup === "g-gift")!;
  assert.equal(gift.customerName, "Yahoo");                      // the wisher, at their own table
  assert.equal(gift.table, "1");
  assert.deepEqual(gift.gift, { from: "Julian", fromTable: "4", fromBill: 1161 });
  assert.equal(gift.idBill, 1164);                               // staff find a bill with no table by its number
  assert.equal(gift.expiresAt, null);
});
test("a normal order keeps its 30 minutes and has no gift", async () => {
  const { db } = fake();
  const o = (await db.listWaiting()).orders.find((x) => x.orderGroup === "g-order")!;
  assert.equal(o.gift, null);
  assert.equal(o.expiresAt?.getTime(), new Date("2026-11-29T02:30:00Z").getTime());
});
test("only gifted wishes are asked for, never a wish nobody gifted; the giver's name is read too", async () => {
  const { db, filters, asked } = fake();
  await db.listWaiting();
  assert.ok(filters.includes("status=pending"));
  assert.ok(filters.includes("or(is_gift_wish.eq.false,id_customer_gifter.not.is.null)"));
  assert.ok(!filters.includes("is_gift_wish=false"));             // the old filter that hid every gift
  assert.ok(asked.some((ids) => ids.includes("julian")));
});
