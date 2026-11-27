// shared/services/supabase/expenses.test.ts — the cloud expenses service sends only what the person chose: a named
// receiver (never a staff id it was not given), a trimmed note or none, the cash move's sign as given.
import { test } from "node:test";
import assert from "node:assert/strict";
import { supabaseExpenses } from "./expenses.ts";

function fake() {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const client = { rpc: (fn: string, args: Record<string, unknown>) => { calls.push({ fn, args }); return Promise.resolve({ data: { id: 4 }, error: null }); } };
  return { calls, db: supabaseExpenses(client as never, () => {}) };
}

test("an expense names its receiver and sends no staff id; an empty note is none", async () => {
  const { calls, db } = fake();
  await db.addExpense("k", { idType: 2, amount: 85000, idCurrency: 1, method: "cash", recipient: " Plumber ", note: "  " });
  assert.equal(calls[0].fn, "record_expenditure");
  assert.equal(calls[0].args.p_recipient_name, "Plumber");
  assert.equal(calls[0].args.p_id_staff_receiver, null);
  assert.equal(calls[0].args.p_note, null);
});

test("taking cash out sends a negative amount; a tip payout says so", async () => {
  const { calls, db } = fake();
  await db.moveCash("k", -18000, 1, true, "tips");
  assert.deepEqual(calls[0].args, { p_request_key: "k", p_amount: -18000, p_id_currency: 1, p_is_tip_payout: true, p_note: "tips" });
});
