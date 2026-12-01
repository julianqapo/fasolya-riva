// shop-pc/server/src/lifecycle.test.ts — TRYING HYBRID AGAIN's guard on the PC (lifecycle.ts): only a PC switched off (or
// whose business moved back to the cloud) may start again, and changes that never reached the cloud are erased only once
// the owner confirmed it (UNSENT_CHANGES until then). A pretend pairing and database: nothing is emptied here.
import { test } from "node:test";
import assert from "node:assert/strict";
import { startLifecycle } from "./lifecycle.ts";
import { PairingError, type Pairing } from "./pairing.ts";
import type { Database } from "./db.ts";
import type { Cloud } from "./cloud.ts";

function setup(stage: string, unsent: number, syncType = "hybrid") {
  const calls: string[] = [];
  const pairing = {
    stage: () => stage, state: () => ({ switch_requested_to: null, sync_type: syncType }), identity: () => ({ slug: "riva", type: "restaurant", id_business: 1 }),
    renew: async () => false, markReady: () => undefined, markReplaced: () => undefined,
    startAgain: async (u: string) => { calls.push(u); },
  } as unknown as Pairing;
  const db = { asLogin: async (_r: string, _c: object, run: (q: (s: string, p: unknown[]) => Promise<{ rows: { n: number }[] }>) => unknown) =>
    run(async () => ({ rows: [{ n: unsent }] })) } as unknown as Database;
  const watched: string[] = [], rpcs: string[] = [];
  const cloud = { rpc: async (name: string) => { rpcs.push(name); return name === "list_print_jobs_cloud" ? [] : {}; },
    watch: (table: string) => { watched.push(table); return () => undefined; } } as unknown as Cloud;
  const life = startLifecycle({ db, dbUrl: "", adminUrl: "", migrationsDir: "", pairing, cloud, syncCloud: cloud, onReady: () => undefined, log: () => undefined });
  return { life, calls, watched, rpcs };
}
const code = async (p: Promise<unknown>) => { try { await p; return "ok"; } catch (e) { return e instanceof PairingError ? e.code : String(e); } };

test("a PC still working may not start again", async () => {
  const { life, calls } = setup("ready", 0);
  assert.equal(await code(life.startAgain("owner", "Right#2026", true)), "INVALID_VALUE");
  assert.deepEqual(calls, []);
  await life.stop();
});

test("switched off with changes the cloud never got: only once the owner confirmed", async () => {
  const { life, calls } = setup("replaced", 3);
  assert.equal(await code(life.startAgain("owner", "Right#2026", false)), "UNSENT_CHANGES", "told first");
  assert.deepEqual(calls, [], "nothing erased");
  assert.equal(await code(life.startAgain("owner", "Right#2026", true)), "ok", "erased once confirmed");
  assert.deepEqual(calls, ["owner"]);
  await life.stop();
});

test("switched off with nothing unsent: no question needed; the setup page is told it may start again", async () => {
  const { life, calls } = setup("replaced", 0);
  assert.ok(life.status().start_again, "the setup page offers it");
  assert.equal(await code(life.startAgain("owner", "Right#2026", false)), "ok");
  assert.deepEqual(calls, ["owner"]);
  await life.stop();
});

test("cloud mode with a shop PC: approved for a cloud business, it prints from the cloud and listens once for every tablet", async () => {
  const { life, rpcs, watched } = setup("approved", 0, "cloud");
  await new Promise((r) => setTimeout(r, 50));
  assert.equal(life.mode(), "cloud", "every request is passed on");
  assert.ok(rpcs.includes("list_print_jobs_cloud"), "it prints from the cloud");
  assert.deepEqual(watched.sort(), ["reservation", "reservation_order", "reservation_order_pending"], "one subscription per table, for the whole PC");
  await life.stop();
  const hybrid = setup("approved", 0, "hybrid");
  assert.equal(hybrid.life.mode(), "local", "approved for a hybrid business: it copies, it does not pass on");
  await hybrid.life.stop();
});
