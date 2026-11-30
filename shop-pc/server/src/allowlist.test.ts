// shop-pc/server/src/allowlist.test.ts — GUARD: the allow-list (allowlist.ts) is exactly the functions the staff app calls.
// A function the staff app starts calling must be added on purpose (or it fails on the shop PC); one it stops calling is
// taken off, so nothing a tablet could call is left open. Reads the staff app's adapters (shared/services/supabase, the
// files its services.ts uses). That each listed function exists on the local database is checked by server.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ALLOWED_FUNCTIONS, CLOUD_ONLY_FUNCTIONS, RELAYED_FUNCTIONS } from "./allowlist.ts";

const dir = new URL("../../../shared/services/supabase/", import.meta.url);
const services = readFileSync(new URL("services.ts", dir), "utf8");
const files = [...services.matchAll(/from "\.\/([a-z-]+)\.ts"/g)].map((m) => m[1]);

test("every function the staff app calls is on the allow-list, the cloud-only list or answered by the PC itself, and nothing else is", () => {
  assert.ok(files.includes("bills") && files.includes("auth"), "the staff app's adapter files are found");
  const called = new Set<string>();
  for (const f of files)
    for (const m of readFileSync(new URL(`${f}.ts`, dir), "utf8").matchAll(/(?:\bcall|\.rpc)(?:<[^()]*?>)?\(\s*"([a-z_]+)"/g)) called.add(m[1]);
  const listed = [...ALLOWED_FUNCTIONS, ...CLOUD_ONLY_FUNCTIONS, ...RELAYED_FUNCTIONS];
  assert.deepEqual([...called].filter((f) => !listed.includes(f)).sort(), [], "called by the staff app but on no list");
  assert.deepEqual(listed.filter((f) => !called.has(f)).sort(), [], "listed but no longer called by the staff app");
  assert.equal(new Set(listed).size, listed.length, "a function is listed twice");
});

test("the functions the server calls itself are never on the allow-list", () => {
  for (const f of ["approve_online_order", "check_staff_password", "apply_sync_batch", "run_daily_jobs", "log_system_error"])
    assert.ok(!ALLOWED_FUNCTIONS.includes(f), f);
});
