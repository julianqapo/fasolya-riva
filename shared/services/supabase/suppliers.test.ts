// shared/services/supabase/suppliers.test.ts — the cloud suppliers service sends each action to the right database
// function with only what the person chose (the total from the supplier's paper, never a unit cost or a rate), and a
// write-off with no payment method. The names themselves are checked against sql/rpc by contract.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { supabaseSuppliers } from "./suppliers.ts";

function fake() {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const client = { rpc: (fn: string, args: Record<string, unknown>) => { calls.push({ fn, args }); return Promise.resolve({ data: { id: 3, id_invoice: 4 }, error: null }); } };
  return { calls, db: supabaseSuppliers(client as never, () => {}) };
}

test("receiving stock sends the paper's total as a purchase on the invoice", async () => {
  const { calls, db } = fake();
  await db.receive("k", 4, 10, 25, 30000, "2027-01-31");
  assert.deepEqual(calls[0], { fn: "receive_stock", args: { p_request_key: "k", p_id_product: 10, p_quantity: 25, p_total_cost: 30000,
    p_source: "purchase", p_id_invoice: 4, p_expiry_date: "2027-01-31" } });
});

test("a write-off sends no payment method, a payment sends its own; the discount names the invoice only", async () => {
  const { calls, db } = fake();
  await db.pay("k1", 4, "write_off", 500, 1, "cash", " rounding ");
  await db.pay("k2", 4, "payment", 500, 1, "card", "");
  await db.setDiscount(4, { type: "amount", value: 1000 });
  assert.equal(calls[0].args.p_payment_method, null);
  assert.equal(calls[1].args.p_payment_method, "card");
  assert.equal(calls[1].args.p_note, null);
  assert.equal(calls[2].args.p_id_reservation, null);
  assert.equal(calls[2].args.p_id_invoice, 4);
});

test("a new invoice returns its id", async () => {
  const { db } = fake();
  assert.equal(await db.addInvoice("k", 1, 2), 4);
});
