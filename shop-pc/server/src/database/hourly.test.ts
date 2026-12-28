// shop-pc/server/src/database/hourly.test.ts — the rule that keeps itself: a database function whose header says the local server
// calls it is really called by this program. Why: run_daily_jobs, cleanup_sync_queue and the erasing of deleted customers were
// written and tested, and nothing on the shop PC ever called them (hourly.ts). What the hourly jobs do is tested on a real
// database in shoppc.int.test.ts.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import type pg from "pg";
import { startHourly } from "./hourly.ts";
import type { Database } from "./db.ts";
import type { Cloud } from "../cloud/cloud.ts";

/** Said to be called by the local server, but not called yet, with the reason. */
const NOT_YET: Record<string, string> = {};

test("every database function the local server is said to call is called by this program", () => {
  const here = new URL("../", import.meta.url), rpc = new URL("../../../../sql/rpc/", import.meta.url);
  const code = readdirSync(here, { recursive: true, encoding: "utf8" }).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts"))
    .flatMap((f) => readFileSync(new URL(f, here), "utf8").split("\n")).filter((line) => !/^\s*(\/\/|\*|\/\*)/.test(line)).join("\n");
  const said = readdirSync(rpc).filter((f) => f.endsWith(".sql") && !f.startsWith("_"))
    .filter((f) => /^-- CALLED BY:(?:.*\n--  +)*.*\blocal server\b/m.test(readFileSync(new URL(f, rpc), "utf8"))).map((f) => f.slice(0, -4));
  assert.ok(said.includes("run_daily_jobs") && said.includes("list_deleted_customers"), "the headers are read");
  assert.deepEqual(said.filter((f) => !new RegExp(`\\b${f}\\b`).test(code)).sort(), Object.keys(NOT_YET).sort());
});

test("hourly skips run_daily_jobs and cleanup_sync_queue until clockTrusted() is true, then runs on wake()", async (t) => {
  const adminQueries: string[] = [];
  const openAdmin = (() => ({
    connect: async () => undefined,
    query: async (sql: string) => { adminQueries.push(sql); return { rows: [] }; },
    end: async () => undefined,
  })) as unknown as (url: string) => pg.Client;

  let cleanups = 0, deletedCalls = 0;
  let releaseDeleted: (() => void) | null = null;
  let holdFirstDeleted = true;
  const db = {
    asLogin: async (_r: string, _c: object, run: (q: (s: string) => Promise<{ rows: object[] }>) => unknown) =>
      run(async (s) => {
        if (s.includes("cleanup_sync_queue")) cleanups++;
        return { rows: [] };
      }),
  } as unknown as Database;
  const cloud = {
    rpc: async (name: string) => {
      if (name === "list_deleted_customers") {
        deletedCalls++;
        if (holdFirstDeleted) {
          holdFirstDeleted = false;
          await new Promise<void>((r) => { releaseDeleted = r; });
        }
        return [];
      }
      return [];
    },
  } as unknown as Cloud;

  let trusted = false;
  const logs: string[] = [];
  const hourly = startHourly({
    adminUrl: "postgres://unused",
    openAdmin,
    db, cloud, idBusiness: 1,
    clockTrusted: () => trusted,
    log: (m) => logs.push(m),
    everyMs: 60_000,
  });
  t.after(() => hourly.stop());

  // wait until the initial round is paused inside eraseDeletedCustomers
  for (let i = 0; i < 100 && !releaseDeleted; i++) await new Promise((r) => setTimeout(r, 5));
  assert.ok(releaseDeleted, "step 3 (deleted customers) still runs while waiting for a verified clock");
  assert.deepEqual(adminQueries, [], "run_daily_jobs did not run before clock was verified");
  assert.equal(cleanups, 0, "cleanup_sync_queue did not run before clock was verified");
  assert.equal(logs.filter((l) => l.includes("verified clock")).length, 1, "logged once");

  // clock becomes trusted WHILE the first round is still in flight -> wake() queues one immediate rerun
  trusted = true;
  hourly.wake();
  (releaseDeleted as () => void)();
  for (let i = 0; i < 100 && cleanups === 0; i++) await new Promise((r) => setTimeout(r, 10));
  assert.deepEqual(adminQueries, ["CALL public.run_daily_jobs()"], "run_daily_jobs ran right after wake()");
  assert.equal(cleanups, 1, "cleanup_sync_queue ran right after wake()");
  assert.equal(deletedCalls, 2, "second round completed after wake()");
});

test("overlapping hourly timer ticks are skipped instead of queuing a back-to-back rerun", async (t) => {
  let runs = 0;
  let releaseFirst: (() => void) | null = null;
  const openAdmin = (() => ({
    connect: async () => undefined,
    query: async () => {
      runs++;
      if (runs === 1) await new Promise<void>((r) => { releaseFirst = r; });
      return { rows: [] };
    },
    end: async () => undefined,
  })) as unknown as (url: string) => pg.Client;
  const db = { asLogin: async (_r: string, _c: object, run: (q: (s: string) => Promise<{ rows: object[] }>) => unknown) => run(async () => ({ rows: [] })) } as unknown as Database;
  const cloud = { rpc: async () => [] } as unknown as Cloud;

  const hourly = startHourly({ adminUrl: "postgres://unused", openAdmin, db, cloud, idBusiness: 1, log: () => undefined, everyMs: 60 });
  t.after(() => hourly.stop());

  for (let i = 0; i < 50 && !releaseFirst; i++) await new Promise((r) => setTimeout(r, 5));
  assert.ok(releaseFirst, "first round is in flight");
  // let at least two timer ticks fire while the first round is still blocked
  await new Promise((r) => setTimeout(r, 150));
  (releaseFirst as () => void)();
  // allow microtasks to flush; must NOT immediately start a second round before the next scheduled interval tick
  await new Promise((r) => setTimeout(r, 15));
  assert.equal(runs, 1, "overlapping interval ticks did not queue an immediate rerun");
});
