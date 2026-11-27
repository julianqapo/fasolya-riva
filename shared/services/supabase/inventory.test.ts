// shared/services/supabase/inventory.test.ts — the cloud inventory service sends each loss to its own database function
// with only the batch, how many and a note, and a batch made in-house as a production with no invoice. Each function it
// calls by a lookup (not checked by contract.test.ts's text search) is checked against sql/rpc here.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { supabaseInventory } from "./inventory.ts";
import type { LossKind } from "../inventory.ts";

function fake() {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const client = { rpc: (fn: string, args: Record<string, unknown>) => { calls.push({ fn, args }); return Promise.resolve({ data: { id: 1 }, error: null }); } };
  return { calls, db: supabaseInventory(client as never, () => {}) };
}

test("each loss goes to its own function, with inputs that exist there", async () => {
  const { calls, db } = fake();
  const kinds: LossKind[] = ["damaged", "write_off", "consumed", "returned_to_supplier"];
  for (const k of kinds) await db.loss(`k-${k}`, k, 7, 2, " ");
  assert.deepEqual(calls.map((c) => c.fn), ["record_damage", "record_write_off", "record_consumption", "record_return_to_supplier"]);
  for (const c of calls) {
    const head = readFileSync(`sql/rpc/${c.fn}.sql`, "utf8").split("\n")[0];
    for (const k of Object.keys(c.args)) assert.ok(head.includes(k), `${c.fn} has no input ${k}`);
    assert.equal(c.args.p_note, null);
  }
});

test("a batch made in-house is a production with no invoice", async () => {
  const { calls, db } = fake();
  await db.produce("k", 11, 5, 12500, null);
  assert.equal(calls[0].fn, "receive_stock");
  assert.equal(calls[0].args.p_source, "production");
  assert.equal(calls[0].args.p_id_invoice, null);
});
