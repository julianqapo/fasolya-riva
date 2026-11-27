// shared/services/supabase/logs.test.ts — the cloud log service asks only for the rows the filters name, newest first, and
// reads "the system" as rows with no staff member.
import { test } from "node:test";
import assert from "node:assert/strict";
import { supabaseLogs } from "./logs.ts";

function fake(rows: unknown[]) {
  const calls: { method: string; args: unknown[] }[] = [];
  const chain: unknown = new Proxy({}, { get(_t, prop: string) {
    if (prop === "then") return (ok: (v: unknown) => void) => ok({ data: rows, error: null });
    return (...args: unknown[]) => { calls.push({ method: prop, args }); return chain; };
  } });
  return { calls, client: { from: () => chain } as never };
}

test("the system's rows are those with no staff member; paging asks for older ids", async () => {
  const { calls, client } = fake([{ id: 5, table_name: "staff", record_id: 1, action: "update", details: null, id_staff: null, created_at: "2026-11-27T00:00:00Z", staff: null }]);
  const r = await supabaseLogs(client, () => {}).list({ from: null, who: "system", table: null, before: 40, limit: 50 });
  assert.ok(calls.some((c) => c.method === "is" && c.args[0] === "id_staff" && c.args[1] === null));
  assert.ok(calls.some((c) => c.method === "lt" && c.args[0] === "id" && c.args[1] === 40));
  assert.deepEqual(r[0].who, { id: null, name: null, isOwner: false });
  assert.deepEqual(r[0].details, {});
});
