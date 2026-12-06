// shop-pc/server/src/tablets/cloud-calls.test.ts — GUARD: the two short lists of cloud-calls.ts name only functions the staff app
// really calls, each once, so a function the app stopped calling is not left routed to the cloud. Reads the staff app's
// adapters (shared/services/supabase, the files its services.ts uses). That every other function the app calls exists on
// the local database and a staff login may run it is checked by server.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { CLOUD_ONLY_FUNCTIONS, RELAYED_FUNCTIONS } from "./cloud-calls.ts";

const dir = new URL("../../../../shared/services/supabase/", import.meta.url);
const services = readFileSync(new URL("services.ts", dir), "utf8");
const files = [...services.matchAll(/from "\.\/([a-z-]+)\.ts"/g)].map((m) => m[1]);

test("the cloud-only and answered-here lists name only functions the staff app calls, each once", () => {
  assert.ok(files.includes("bills") && files.includes("auth"), "the staff app's adapter files are found");
  const called = new Set<string>();
  for (const f of files)
    for (const m of readFileSync(new URL(`${f}.ts`, dir), "utf8").matchAll(/(?:\bcall|\.rpc)(?:<[^()]*?>)?\(\s*"([a-z_]+)"/g)) called.add(m[1]);
  const listed = [...CLOUD_ONLY_FUNCTIONS, ...RELAYED_FUNCTIONS];
  assert.deepEqual(listed.filter((f) => !called.has(f)).sort(), [], "listed but no longer called by the staff app");
  assert.equal(new Set(listed).size, listed.length, "a function is listed twice");
});
