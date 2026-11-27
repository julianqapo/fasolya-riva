// shared/services/supabase/bills.test.ts — the cloud bills service sends each action to the right database function with
// the right inputs (only what the person chose: never a price or a total, MINIMUM INPUT RULE) and turns a refusal into
// its code. A fake client records the calls; the names themselves are checked against sql/rpc by contract.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { supabaseBills } from "./bills.ts";
import { errorCode } from "../errors.ts";

function fake(reply: { data?: unknown; error?: unknown } = { data: { id: 7, id_reservation: 9 } }) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const client = { rpc: (fn: string, args: Record<string, unknown>) => { calls.push({ fn, args }); return Promise.resolve({ data: reply.data ?? null, error: reply.error ?? null }); } };
  return { calls, db: supabaseBills(client as never, () => {}) };
}

test("send passes the product, quantity and a trimmed note only", async () => {
  const { calls, db } = fake();
  await db.send("key", 9, [{ idProduct: 1, quantity: 2, note: " no onion " }, { idProduct: 5, quantity: 1, note: "  " }]);
  assert.deepEqual(calls[0], { fn: "send_order", args: { p_request_key: "key", p_id_reservation: 9,
    p_lines: [{ id_product: 1, quantity: 2, note: "no onion" }, { id_product: 5, quantity: 1 }] } });
});

test("a cash payment with change sends the change in the same currency; a card payment sends none", async () => {
  const { calls, db } = fake();
  await db.pay("k1", 9, { amount: 50000, idCurrency: 1, method: "cash", change: 5000 });
  await db.pay("k2", 9, { amount: 20000, idCurrency: 1, method: "card", change: 0 });
  assert.equal(calls[0].args.p_change_id_currency, 1);
  assert.equal(calls[1].args.p_change_id_currency, null);
});

test("close sends the settle way with only its own fields", async () => {
  const { calls, db } = fake();
  await db.close("k", 9, { way: "debt", idCustomer: 4 });
  await db.close("k2", 9, { way: "none" });
  assert.equal(calls[0].args.p_settle_way, "debt");
  assert.equal(calls[0].args.p_id_business_customer, 4);
  assert.equal(calls[0].args.p_amount, null);
  assert.equal(calls[1].args.p_settle_way, null);
});

test("a refusal arrives as its database code", async () => {
  const { db } = fake({ error: { message: "bill 9 is closed", details: '{"code":"BILL_CLOSED"}' } });
  assert.equal(await db.cancelLine(3, false).then(() => "OK", errorCode), "BILL_CLOSED");
});
