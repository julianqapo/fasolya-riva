// shared/services/supabase/staff.test.ts — the cloud staff service sends a kept password as null (never an empty one,
// which the database would refuse as weak) and never sends is_admin (OWNER ROW RULE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { supabaseStaff } from "./staff.ts";

function fake() {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const client = { rpc: (fn: string, args: Record<string, unknown>) => { calls.push({ fn, args }); return Promise.resolve({ data: { id: 5 }, error: null }); } };
  return { calls, db: supabaseStaff(client as never, () => {}) };
}

test("update keeps the password with null and never sends is_admin", async () => {
  const { calls, db } = fake();
  await db.update({ id: 2, username: "sara", isOwner: false, isActive: true, permissions: [] }, { username: "sara", password: null, isActive: false, removed: false });
  assert.equal(calls[0].fn, "update_staff");
  assert.equal(calls[0].args.p_password, null);
  assert.ok(!Object.keys(calls[0].args).some((k) => k.includes("admin")));
});
