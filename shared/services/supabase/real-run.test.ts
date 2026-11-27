// shared/services/supabase/real-run.test.ts — fixes from the first run on the real development database (2026-11-27),
// each checked against a fake client that records the query and answers with rows:
//   - Reports counted an empty bill (opened by mistake, closed at 0) as a sale, lowering the average bill;
//   - Inventory showed a batch's invoice by its row id ("Invoice 163") where Suppliers shows its number ("Invoice 1").
import { test } from "node:test";
import assert from "node:assert/strict";
import { supabaseReports } from "./reports.ts";
import { supabaseInventory } from "./inventory.ts";

/** A pretend Supabase client: `from(table)` records every filter called and resolves to that table's rows. */
function fake(rows: Record<string, unknown[]>, rpc: unknown = []) {
  const calls: { table: string; method: string; args: unknown[] }[] = [];
  const query = (table: string) => {
    const q: Record<string, unknown> = {};
    const chain = new Proxy(q, {
      get(_t, prop: string) {
        if (prop === "then") return (ok: (v: unknown) => void) => ok({ data: rows[table] ?? [], error: null });
        return (...args: unknown[]) => { calls.push({ table, method: prop, args }); return chain; };
      },
    });
    return chain;
  };
  const client = { from: (t: string) => query(t), rpc: () => Promise.resolve({ data: rpc, error: null }) };
  return { calls, client: client as never };
}

test("Reports count only bills that had something on them", async () => {
  const { calls, client } = fake({ currency: [{ id: 1, code: "CAD", symbol: "$", decimal_places: 2, is_base: true }],
    reservation: [{ total: 2800, final_total: 2520 }, { total: 1400, final_total: 1400 }] });
  const r = await supabaseReports(client, () => {}).load(new Date(0));
  assert.ok(calls.some((c) => c.table === "reservation" && c.method === "gt" && c.args[0] === "total" && c.args[1] === 0));
  assert.deepEqual(r.sales, { bills: 2, total: 3920, discounts: 280 });
});

test("Inventory names a batch's invoice by its number, never its row id", async () => {
  const { client } = fake({
    currency: [{ id: 1, code: "CAD", symbol: "$", decimal_places: 2, is_base: true }],
    product_finish: [{ id: 9, source: "purchase", id_invoice: 163, quantity: 24, item_left: 24, expiry_date: null, created_at: "2026-11-27T04:00:00Z",
      invoice: { id_currency: 1, inv_num: 1 } }],
    product_finish_movement: [],
  });
  const { batches } = await supabaseInventory(client, () => {}).product(6);
  assert.equal(batches[0].invoiceNumber, 1);
  assert.equal(batches[0].idInvoice, 163);
});
