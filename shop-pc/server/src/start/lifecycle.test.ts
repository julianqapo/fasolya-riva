// shop-pc/server/src/start/lifecycle.test.ts — TRYING HYBRID AGAIN's guard on the PC (lifecycle.ts): only a PC switched off (or
// whose business moved back to the cloud, or whose copy was refused as LOCAL_NOT_EMPTY) may start again, and changes that never reached the cloud are erased only once
// the owner confirmed it (UNSENT_CHANGES until then). A pretend pairing and database: nothing is emptied here. Also: a finished copy ends the cloud's switch (hybrid_started) before the PC is ready; a login to the cloud it could not renew is asked for again within a minute; a PC given to another business starts its program again.
import { test } from "node:test";
import assert from "node:assert/strict";
import { startLifecycle } from "./lifecycle.ts";
import { DownloadError } from "./download.ts";
import { Readable } from "node:stream";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { endlessUpload } from "../tests/endless-upload.ts";
import { createHandler } from "../tablets/server.ts";
import { createPairing, PairingError, pcId, pcSecret, type OwnCopy, type Pairing } from "./pairing.ts";
import { DatabaseAway, openDatabase, type Database } from "../database/db.ts";
import { reportTo } from "../tablets/guard.ts";
import { CloudError, type Cloud } from "../cloud/cloud.ts";
import { signJwt, verifyJwt } from "../tablets/jwt.ts";

/** A pretend database and cloud: nothing is emptied, printed or sent. */
function pretend(unsent: number) {
  // one error row of this PC waits to be sent (next_system_errors) until it is marked sent
  let waiting = [{ id: 1, error_code: "CERTIFICATE_NOT_RENEWED" }];
  const db = { asLogin: async (_r: string, _c: object, run: (q: (s: string, p: unknown[]) => Promise<{ rows: object[] }>) => unknown) =>
    run(async (s) => {
      if (s.includes("next_system_errors")) return { rows: [{ r: waiting }] };
      if (s.includes("mark_system_errors_synced")) { waiting = []; return { rows: [{ r: 1 }] }; }
      return { rows: [{ n: unsent }] };
    }) } as unknown as Database;
  const watched: string[] = [], rpcs: string[] = [];
  const cloud = { rpc: async (name: string, body?: { p_step?: string }) => { rpcs.push(body?.p_step ?? name); return name === "list_print_jobs_cloud" || name === "list_deleted_customers" ? [] : {}; },
    watch: (table: string) => { watched.push(table); return () => undefined; } } as unknown as Cloud;
  return { db, cloud, watched, rpcs };
}

function setup(stage: string, unsent: number, syncType = "hybrid", more: { switchTo?: string | null; download?: () => Promise<{ rows: number; logMaxId: number }>; onOlder?: () => void; downloadLog?: (o: { logMaxId?: number; from?: number; onPage?: (next: number) => void }) => Promise<number | null>; logCopied?: () => Promise<boolean>; logDownloadUntil?: () => Promise<number | null>; startSync?: (o: { onReplaced: () => void }) => { wake(): void; move(): null; stop(): Promise<void> }; onStopWork?: () => void; onSignOut?: () => void; clockTrusted?: () => boolean } = {}) {
  const calls: string[] = [];
  const pairing = {
    stage: () => stage, state: () => ({ switch_requested_to: more.switchTo ?? null, sync_type: syncType, id_local_server: "pc",
      local_ready: stage === "ready" || (stage === "replaced" && syncType === "hybrid") }),
    identity: () => ({ slug: "riva", type: "restaurant", id_business: 1 }),
    renew: async () => false, markReady: () => { calls.push("ready"); stage = "ready"; }, markReplaced: () => { stage = "replaced"; },
    startAgain: async (u: string) => { calls.push(u); },
    signOut: async (o: { username?: string; allowWithoutLogin?: boolean }) => { calls.push(`signout:${o.username ?? (o.allowWithoutLogin ? "here" : "none")}`); stage = "unpaired"; },
  } as unknown as Pairing;
  const { db, cloud, watched, rpcs } = pretend(unsent);
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud, syncCloud: cloud, onReady: () => undefined, log: () => undefined,
    zone: async () => "Asia/Baghdad",
    onOlder: more.onOlder, download: more.download as never, downloadLog: more.downloadLog as never, logCopied: more.logCopied ?? (async () => false), logDownloadUntil: more.logDownloadUntil ?? (async () => null), startSync: more.startSync as never, onStopWork: more.onStopWork, onSignOut: more.onSignOut, clockTrusted: more.clockTrusted });
  return { life, calls, watched, rpcs, setStage: (next: string) => { stage = next; } };
}
/** This PC's own database: it holds Riva's copy at that stage, or nothing. */
const own = (stage: OwnCopy["stage"] | null) => ({ read: async () => ({ built: "1", copy: stage && { id_business: 1, slug: "riva", type: "restaurant",
  pc: pcId(pcSecret("key", "1")), replaced: false, stage } }), open: async () => undefined });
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

// a switched-off PC stops what main.ts started at onReady: the app orders, "Ask for the bill" and the online payments. Before,
// they asked the cloud every 20 seconds to 5 minutes, refused every time, for as long as the program ran
test("switched off: the app orders, bill requests and online payments stop too", async () => {
  let stopped = 0;
  const { life } = setup("replaced", 0, "hybrid", { onStopWork: () => { stopped++; } });
  for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r));
  assert.ok(stopped >= 1, "told to stop");
  await life.stop();
});

test("sync onReplaced calls onStopWork immediately without waiting for the next 30-minute tick", async () => {
  let stopped = 0, syncStopped = 0, triggerReplaced: (() => void) | null = null;
  const { life } = setup("ready", 0, "hybrid", {
    logCopied: async () => true,
    onStopWork: () => { stopped++; },
    startSync: (o) => {
      triggerReplaced = o.onReplaced;
      return { wake: () => undefined, move: () => null, stop: async () => { syncStopped++; } };
    },
  });
  for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r));
  assert.ok(triggerReplaced, "sync started");
  assert.equal(stopped, 0);
  (triggerReplaced as () => void)();
  assert.equal(stopped, 1, "onStopWork called right away");
  assert.equal(syncStopped, 1, "sync stopped right away");
  await life.stop();
});

test("closed business: lookOnce stops all background workers and calls onStopWork", async () => {
  let stopped = 0, syncStopped = 0;
  const { life, setStage } = setup("ready", 0, "hybrid", {
    logCopied: async () => true,
    onStopWork: () => { stopped++; },
    startSync: () => ({ wake: () => undefined, move: () => null, stop: async () => { syncStopped++; } }),
  });
  for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r));
  assert.deepEqual([stopped, syncStopped], [0, 0]);
  setStage("closed");
  await life.check();
  assert.equal(stopped, 1, "onStopWork called when business closes");
  assert.equal(syncStopped, 1, "sync worker stopped when business closes");
  await life.stop();
});

test("cloud mode with a shop PC: approved for a cloud business, it prints from the cloud and listens once for every tablet", async () => {
  const { life, rpcs, watched } = setup("approved", 0, "cloud");
  await new Promise((r) => setTimeout(r, 50));
  assert.equal(life.mode(), "cloud", "every request is passed on");
  assert.ok(rpcs.includes("list_print_jobs_cloud"), "it prints from the cloud");
  assert.ok(rpcs.includes("push_system_errors"), "its own error rows reach the developer (its certificate not renewed)");
  assert.ok(!rpcs.includes("list_deleted_customers"), "the cloud does its own hourly jobs (hourly.ts)");
  assert.deepEqual(watched.sort(), ["booking", "business_sync", "reservation", "reservation_order", "reservation_order_pending"], "one subscription per table, for the whole PC");
  await life.stop();
  const hybrid = setup("approved", 0, "hybrid");
  assert.equal(hybrid.life.mode(), "local", "approved for a hybrid business: it copies, it does not pass on");
  await hybrid.life.stop();
});

// the move to the shop PC (owner, 2026-12-02): the copy goes on where it stopped (download.ts), so a retry after a lost
// answer opens the PC; before, a finished copy tried again was refused for good (LOCAL_NOT_EMPTY) while the cloud was frozen
const copied = async () => ({ rows: 10, logMaxId: 0 });
const settle = () => new Promise((r) => setTimeout(r, 50));
test("the move: copied, then the cloud is told, then the PC opens", async () => {
  const { life, calls, rpcs } = setup("preparing", 0, "hybrid", { switchTo: "hybrid", download: copied });
  await settle();
  assert.ok(rpcs.includes("hybrid_started"), "the cloud is told");
  assert.ok(rpcs.includes("list_deleted_customers"), "from then on the hourly jobs are this PC's (hourly.ts)");
  assert.ok(calls.includes("ready"), "and the PC opens");
  await life.stop();
});

test("the move: the cloud already has 'I have started' (its answer was lost): the PC only opens", async () => {
  const { life, calls, rpcs } = setup("preparing", 0, "hybrid", { switchTo: null, download: copied });
  await settle();
  assert.ok(!rpcs.includes("hybrid_started"), "not told twice (the cloud would refuse it)");
  assert.ok(calls.includes("ready"), "the PC opens");
  await life.stop();
});

// before, a copy that failed at every try said "Something went wrong" on the PC and nothing to anybody else, while the cloud stayed closed
test("the first copy fails: the setup page says why, the developer is told, and the error rows go before the PC is ready", async () => {
  const told: string[] = [];
  reportTo(async (what, e) => { told.push(`${what}: ${e.message}`); return true; });
  try {
    for (const [error, problem, tell] of [
      [new Error("duplicate key value"), "UNKNOWN", ["the first copy of the business: duplicate key value"]],
      [new CloudError("UNKNOWN", 400, "column x does not exist"), "UNKNOWN", ["the first copy of the business: column x does not exist"]],
      [Object.assign(new Error("could not extend file"), { code: "53100" }), "DISK_FULL", ["the first copy of the business: could not extend file"]],
      [Object.assign(new Error("connect ECONNREFUSED"), { code: "ECONNREFUSED" }), "DATABASE_AWAY", ["a background job: connect ECONNREFUSED"]],
      [new DatabaseAway(new Error("connect ECONNREFUSED again")), "DATABASE_AWAY", ["a background job: connect ECONNREFUSED again"]],
      [new CloudError("CLOUD_UNREACHABLE", 502), "CLOUD_UNREACHABLE", []],
      [new DownloadError("PC_OLDER", "business.brand_new"), "PC_OLDER", []],
    ] as const) {
      told.length = 0;
      const { life, rpcs } = setup("preparing", 0, "hybrid", { switchTo: "hybrid", download: async () => { throw error; } });
      await settle();
      assert.deepEqual([life.status().problem, told], [problem, [...tell]], error.message);
      assert.ok(rpcs.includes("push_system_errors"), "the rows that say why reach the cloud now");
      await life.stop();
    }
  } finally { reportTo(null); }
});

test("the move: a PC holding another business's data may be emptied by the owner (Start again on this PC)", async () => {
  const { life, calls } = setup("preparing", 0, "hybrid", { switchTo: "hybrid",
    download: async () => { throw new DownloadError("LOCAL_NOT_EMPTY", "another business"); } });
  await settle();
  assert.equal(life.status().problem, "LOCAL_NOT_EMPTY");
  assert.ok(life.status().start_again, "the setup page offers Start again on this PC");
  assert.equal(await code(life.startAgain("owner", "Right#2026", false)), "ok");
  assert.ok(calls.includes("owner"), "emptied with the owner's login");
  await life.stop();
});

test("the answer to the request was lost: the PC looks at the cloud at once and the setup page goes on by itself", async (t) => {
  const st = { pending: false, lose: true };
  const pairing = await createPairing({ own: own(null), key: "key", cloudUrl: "http://cloud.test", cloudKey: "k", fetch: (async (url: string, o: { body: string }) => {
    if (String(url).includes("request_local_server")) { st.pending = true; throw new TypeError("fetch failed"); }
    if (!o.body.includes('"server"')) return new Response(JSON.stringify({ token: "staff.x" }), { status: 200 });
    if (st.pending && st.lose) { st.lose = false; throw new TypeError("fetch failed"); }   // still no Wi-Fi at the first look
    return new Response(JSON.stringify(st.pending ? { code: "SERVER_NOT_APPROVED", slug: "riva", asked_by: "sara", asked_at: "2026-12-03T09:10:00+00:00" } : { code: "SERVER_NOT_ACTIVE" }), { status: 403 });
  }) as never });
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  const { db, cloud } = pretend(0);
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "", adminUrl: "", migrationsDir: "", pairing, cloud, syncCloud: cloud, onReady: () => undefined, log: () => undefined, zone: async () => null });
  await settled();
  assert.equal(life.status().stage, "unpaired");
  assert.equal(await code(life.ask("riva", "sara", "Right#2026")), "CLOUD_UNREACHABLE");
  await settled();
  assert.deepEqual([life.status().stage, life.status().problem], ["unpaired", "CLOUD_UNREACHABLE"], "looked at once, still no internet");
  t.mock.timers.tick(60_000); await settled();
  assert.deepEqual([life.status().stage, life.status().asked_by, life.status().problem], ["waiting", "sara", null], "a minute later");
  t.mock.timers.reset();
  await life.stop();
});

// before, it was tried once at each start: one lost connection on the first evening, and the business could not move back to
// the cloud (sync_barrier_lock: LOG) until the PC was restarted
test("the old change history: a try that fails is made again every 5 minutes, from where it stopped, until it is done", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  const tries: (number | undefined)[] = [];
  const { life } = setup("ready", 0, "hybrid", { downloadLog: async (o) => {
    tries.push(o.from);
    if (tries.length === 1) { o.onPage?.(3000); throw new CloudError("CLOUD_UNREACHABLE", 0, "the internet dropped"); }
    if (tries.length === 2) throw new Error("the database is restarting");
    return 500;
  } });
  const pass = async (ms: number) => { t.mock.timers.tick(ms); await settled(); };
  await settled();
  assert.deepEqual(tries, [0]);
  await pass(4 * 60_000);
  assert.equal(tries.length, 1, "not at once again");
  await pass(60_000); await pass(5 * 60_000);
  assert.deepEqual(tries, [0, 3000, 3000], "on from the page it stopped at");
  await pass(60 * 60_000);
  assert.equal(tries.length, 3, "done: never again");
  t.mock.timers.reset();
  await life.stop();
});

// every start after the first days: the old Log rows are here, so the cloud is asked nothing (0329). Before, every start asked it
// to count every table of the business, for nothing, and a count longer than the cloud allows failed every 5 minutes for good
test("the old change history: copied long ago, the cloud is asked nothing at a start", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  let tries = 0;
  const { life, rpcs } = setup("ready", 0, "hybrid", { logCopied: async () => true, downloadLog: async () => { tries++; return null; } });
  await settled();
  await (async () => { t.mock.timers.tick(10 * 60_000); await settled(); })();
  assert.equal(tries, 0, "never copied again");
  assert.equal(rpcs.filter((r) => r === "download_rows").length, 0, "nothing counted on the cloud");
  t.mock.timers.reset();
  await life.stop();
});

// 0410: while old Log rows are still being copied, copyLog uses the saved pre-hybrid cutoff (business_sync.log_download_until)
// and never re-reads the live cloud MAX(log.id), which rises as new local Log rows sync up to the cloud
test("the old change history: uses the saved log_download_until cutoff across retries without asking the cloud for live max", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  const seen: { logMaxId?: number; from?: number }[] = [];
  const { life, rpcs } = setup("ready", 0, "hybrid", {
    logDownloadUntil: async () => 50000,
    downloadLog: async (o) => {
      seen.push({ logMaxId: o.logMaxId, from: o.from });
      if (seen.length === 1) { o.onPage?.(1000); throw new CloudError("CLOUD_UNREACHABLE", 0, "dropped"); }
      return 200;
    },
  });
  await settled();
  t.mock.timers.tick(5 * 60_000);
  await settled();
  assert.deepEqual(seen, [{ logMaxId: 50000, from: 0 }, { logMaxId: 50000, from: 1000 }], "same saved cutoff on every try");
  assert.equal(rpcs.filter((r) => r === "download_rows").length, 0, "never re-reads live cloud log_max_id");
  t.mock.timers.reset();
  await life.stop();
});

test("the old change history: a PC that stopped its work meanwhile asks for no more", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  let tries = 0;
  const { life } = setup("ready", 0, "hybrid", { downloadLog: async () => { tries++; throw new CloudError("SERVER_REPLACED", 400); } });
  await settled();
  assert.equal(tries, 1);
  const end = life.stop();
  t.mock.timers.tick(10 * 60_000); await settled();
  assert.equal(tries, 1);
  t.mock.timers.reset();
  await end;
});

test("the program is older than the cloud: the new version is looked for at once, and once, not at every try", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 10; i++) await new Promise((r) => setImmediate(r)); };
  let tries = 0, looked = 0;
  const { life } = setup("preparing", 0, "hybrid", { switchTo: "hybrid", onOlder: () => { looked++; },
    download: async () => { tries++; throw new DownloadError("PC_OLDER", "business.brand_new"); } });
  await settled();
  assert.equal(life.status().problem, "PC_OLDER");
  assert.equal(looked, 1);
  for (let i = 0; i < 3; i++) { t.mock.timers.tick(60_000); await settled(); }
  assert.ok(tries > 1, `the copy is tried again (${tries})`);
  assert.equal(looked, 1);
  t.mock.timers.reset();
  await life.stop();
});

// before, a PC whose login ran out waited 30 minutes after one try that failed (a PC ready before the router after a day
// off), and app orders reached no tablet until then
test("the internet is down when the PC starts, so it has no login to the cloud: it gets one within a minute of its return", async (t) => {
  const now = 1_800_000_000;
  let online = false, asked = 0;
  const pairing = await createPairing({ own: own("ready"), key: "key", cloudUrl: "http://cloud.test", cloudKey: "k", now: () => now, fetch: async () => {
    asked++;
    if (!online) throw new TypeError("fetch failed");
    return new Response(JSON.stringify({ server_token: "new.login.1", sync_token: "new.sync.1", expires_at: now + 86400, id_business: 1, slug: "riva", type: "restaurant",
      sync_type: "hybrid", switch_requested_to: null }), { status: 200 });
  } });
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const pass = async (ms: number) => { t.mock.timers.tick(ms); await new Promise((r) => setImmediate(() => setImmediate(r))); };
  const { db, cloud } = pretend(0);
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "postgres://nobody@127.0.0.1:1/none", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud, syncCloud: cloud,
    onReady: () => undefined, log: () => undefined, zone: async () => null });
  await pass(0);
  assert.equal(asked, 1, "asked at the start, no answer");
  assert.equal(life.status().problem, "CLOUD_UNREACHABLE");
  online = true;
  await pass(60_000);
  assert.equal(pairing.login("server"), "new.login.1", "a minute later it has its new login");
  assert.equal(life.status().problem, null);
  await pass(60_000);
  assert.equal(asked, 2, "then it is back to its half hour");
  t.mock.timers.reset();
  await life.stop();
});

// before, the end of the login was judged once with the wrong time: a PC that started in 2020 kept a login that had run out
test("the PC's clock was years behind and is set right: its run-out login to the cloud is renewed at once", async (t) => {
  const real = 1_800_000_000;
  let now = real - 6 * 365 * 86400, asked = 0;
  const pairing = await createPairing({ own: own("ready"), key: "key", cloudUrl: "http://cloud.test", cloudKey: "k", now: () => now, fetch: async () => {
    asked++;
    return new Response(JSON.stringify({ server_token: `login.${asked}`, sync_token: "new.sync.1", expires_at: asked === 1 ? real - 3600 : real + 86400, id_business: 1, slug: "riva", type: "restaurant",
      sync_type: "hybrid", switch_requested_to: null }), { status: 200 });
  } });
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = () => new Promise((r) => setImmediate(() => setImmediate(r)));
  const { db, cloud } = pretend(0);
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "postgres://nobody@127.0.0.1:1/none", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud, syncCloud: cloud,
    onReady: () => undefined, log: () => undefined, zone: async () => null });
  await settled();
  assert.equal(asked, 1, "its login ran out meanwhile, but in 2020 it looks good for years");
  now = real;
  life.clockChanged();
  await settled();
  assert.equal(pairing.login("server"), "login.2", "the clock is right: renewed without waiting half an hour");
  t.mock.timers.reset();
  await life.stop();
});

// before, a look that failed halfway ended the whole program; caught only, it would have ended the loop instead
test("a look at the cloud that fails halfway is made again in a minute", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 5; i++) await new Promise((r) => setImmediate(r)); };
  let looks = 0;
  const pairing = { stage: () => "waiting", identity: () => null, renew: async () => false,
    state: () => { if (++looks === 1) throw new Error("ENOSPC: no space left on device"); return { sync_type: "cloud", moved: false }; } } as unknown as Pairing;
  const { db, cloud } = pretend(0);
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud, syncCloud: cloud, onReady: () => undefined, log: () => undefined, zone: async () => null });
  await settled();
  assert.equal(looks, 1, "failed");
  t.mock.timers.tick(60_000);
  await settled();
  assert.ok(looks > 1, "looked again");
  t.mock.timers.reset();
  await life.stop();
});

// before, the program went on with what it had set up for the first business: Adam's tablets found riva.local.fasolya.com
test("a PC given to another business: the program starts again for it before anything else; for the same business it does not", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = async () => { for (let i = 0; i < 5; i++) await new Promise((r) => setImmediate(r)); };
  const riva = { slug: "riva", type: "restaurant", id_business: 1 }, adam = { slug: "adam", type: "restaurant", id_business: 2 };
  const of = async (atStart: typeof riva | null, then: (typeof riva | null)[]) => {
    let who = atStart, again = 0, copies = 0;
    const pairing = { stage: () => (who ? "preparing" : "waiting"), identity: () => who, renew: async () => false,
      state: () => ({ sync_type: "hybrid", switch_requested_to: null, moved: false }), markReady: async () => undefined } as unknown as Pairing;
    const { db, cloud } = pretend(0);
    const life = startLifecycle({ send: async () => undefined, db, dbUrl: "", adminUrl: "", migrationsDir: "", pairing, cloud, syncCloud: cloud, onReady: () => undefined, log: () => undefined,
      zone: async () => null, onOtherBusiness: () => { again++; }, download: async () => { copies++; throw new CloudError("CLOUD_UNREACHABLE", 502, "-"); } });
    await settled();
    for (const next of then) { who = next; copies = 0; void life.check(); await settled(); }
    await life.stop();
    return { again, copies };
  };
  assert.deepEqual(await of(riva, [null, adam]), { again: 1, copies: 0 }, "Riva's PC, emptied, then approved for Adam: nothing is copied before the new start");
  assert.deepEqual(await of(null, [riva, null, adam]), { again: 1, copies: 0 }, "also when the program started with no business");
  assert.deepEqual(await of(riva, [null, riva]), { again: 0, copies: 1 }, "started again for Riva herself: it goes on");
  assert.deepEqual(await of(null, [adam]), { again: 0, copies: 1 }, "a new PC's first business: it goes on");
  t.mock.timers.reset();
});

// the owner's switch (owner, 2026-12-02): heard live, never asked for every 15 seconds. The cloud's answers come from `answer`,
// so each test says what the owner did; `asked` counts the requests the PC made
async function cloudPc(t: { mock: { timers: { enable(o: { apis: "setTimeout"[] }): void; tick(ms: number): void; reset(): void } } }) {
  const now = 1_800_000_000;
  const st = { switched: false, online: true, asked: 0, hold: null as Promise<void> | null };
  const pairing = await createPairing({ own: own(null), key: "key", cloudUrl: "http://cloud.test", cloudKey: "k", now: () => now, fetch: async () => {
    st.asked++;
    if (!st.online) throw new TypeError("fetch failed");
    const answer = JSON.stringify({ server_token: "a.1", sync_token: "a.2", expires_at: now + 86400, id_business: 1, slug: "riva", type: "restaurant",
      sync_type: "cloud", switch_requested_to: st.switched ? "hybrid" : null });
    if (st.hold) await st.hold;
    return new Response(answer, { status: 200 });
  } });
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { db, cloud, rpcs } = pretend(0);
  let tell = () => {}, reconnect = () => {};
  const orders = { change: () => {}, reconnect: () => {} };
  const live = { ...cloud, watch: (table: string, onChange: () => void, onConnected: () => void) => {
    if (table === "business_sync") { tell = onChange; reconnect = onConnected; }
    if (table === "reservation_order") { orders.change = onChange; orders.reconnect = onConnected; }
    return () => undefined;
  } } as unknown as Cloud;
  const settled = async () => { for (let i = 0; i < 5; i++) await new Promise((r) => setImmediate(r)); };
  // the copy never ends here: the test is over once it begins
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud: live, syncCloud: live, onReady: () => undefined,
    log: () => undefined, zone: async () => null, download: (() => new Promise(() => undefined)) as never });
  await settled();
  return { st, life, settled, orders, looks: () => rpcs.filter((n) => n === "list_print_jobs_cloud").length, tell: () => tell(), reconnect: () => reconnect(), pass: async (ms: number) => { t.mock.timers.tick(ms); await settled(); },
    end: async () => { t.mock.timers.reset(); await life.stop(); } };
}

test("a PC that only prints asks the cloud every 30 minutes, not every 15 seconds", async (t) => {
  const pc = await cloudPc(t);
  assert.equal(pc.st.asked, 1, "at the start");
  for (let i = 0; i < 100; i++) await pc.pass(15_000);   // 25 minutes
  assert.equal(pc.st.asked, 1, "nothing asked for 25 minutes");
  await pc.pass(5 * 60_000);
  assert.equal(pc.st.asked, 2);
  await pc.end();
});

test("cloud printing: asked at once when an order changes or the live connection comes back, else once a minute, not every 5 seconds", async (t) => {
  const pc = await cloudPc(t);
  assert.equal(pc.looks(), 1, "at the start");
  for (let i = 0; i < 12; i++) await pc.pass(5_000);
  assert.equal(pc.looks(), 2, "one request in a minute, not twelve");
  pc.orders.change(); await pc.settled();
  assert.equal(pc.looks(), 3, "an order was sent: at once");
  pc.orders.reconnect(); await pc.settled();
  assert.equal(pc.looks(), 4, "the connection was down, an order may have been missed: at once");
  await pc.end();
});

test("the owner taps Switch to the shop PC: the cloud tells the PC, which asks once and starts copying", async (t) => {
  const pc = await cloudPc(t);
  pc.st.switched = true;
  pc.tell();
  await pc.settled();
  assert.equal(pc.st.asked, 2, "asked once");
  assert.equal(pc.life.status().stage, "preparing");
  await pc.end();
});

test("the message was lost: the PC looks again when its live connection comes back, or at Check now", async (t) => {
  const a = await cloudPc(t);
  a.st.switched = true;
  a.reconnect();
  await a.settled();
  assert.equal(a.life.status().stage, "preparing", "at the reconnect");
  await a.end();
  const b = await cloudPc(t);
  await b.life.check();
  assert.deepEqual([b.life.status().stage, b.life.status().problem], ["approved", null], "not switched yet");
  b.st.online = false;
  await b.life.check();
  assert.equal(b.life.status().problem, "CLOUD_UNREACHABLE", "no internet: the page says so");
  b.st.online = true; b.st.switched = true;
  await b.life.check();
  assert.deepEqual([b.life.status().stage, b.life.status().problem], ["preparing", null], "Check now: it copies");
  await b.end();
});

test("the owner taps while an older answer is under way: asked once more, never left for 30 minutes", async (t) => {
  const pc = await cloudPc(t);
  let release = () => {};
  pc.st.hold = new Promise((r) => { release = r; });
  const first = pc.life.check();           // the cloud answers "no", slowly
  await pc.settled();
  pc.st.switched = true;
  for (let i = 0; i < 20; i++) pc.tell();  // the tap, and a flood of messages
  release(); pc.st.hold = null;
  await first;
  assert.equal(pc.st.asked, 3, "once more, not once per message");
  assert.equal(pc.life.status().stage, "preparing");
  await pc.end();
});

// before, Check now and Ask again needed no login: anyone on the Wi-Fi read who asked for the PC (a staff username), its network
// cards and its unsent changes, and could cancel a staff member's request. Example: a customer on Riva's Wi-Fi
test("Check now and Ask again: at the PC itself with no login, from another device only with a login, as the status", async () => {
  let checked = 0, cancelled = 0;
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: { check: async () => { checked++; }, startOver: () => { cancelled++; },
      status: () => ({ stage: checked ? "preparing" : "approved", slug: "riva", asked_by: "waiter", problem: null }) } as never,
    identity: () => ({ slug: "riva", type: "restaurant", ready: false }) });
  const call = (method: string, path: string, from: string) => new Promise<{ status: number; body: Record<string, unknown> }>((resolve) => {
    // the PC itself asks at localhost (the installer's page); a tablet at the shop's name
    const host = from === "127.0.0.1" ? "localhost:3400" : "riva.local.fasolya.com";
    const req = Object.assign(Readable.from([]), { method, url: path, headers: { host }, socket: { remoteAddress: from } });
    let status = 0;
    const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: (b: string) => resolve({ status, body: JSON.parse(b) }) };
    void handler(req as never, res as never);
  });
  for (const path of ["/setup/v1/check", "/setup/v1/start-over"]) {
    const r = await call("POST", path, "192.168.1.50");
    assert.equal(r.status, 401, `${path}: a tablet with no login`);
    assert.equal(r.body.code, "LOGIN_AGAIN");
    assert.equal(r.body.asked_by, undefined, "nothing of the status");
  }
  assert.deepEqual([checked, cancelled], [0, 0], "and nothing done");
  assert.notEqual((await call("GET", "/setup/v1/check", "127.0.0.1")).status, 200, "a link or a picture on another page cannot set it off");
  const r = await call("POST", "/setup/v1/check", "127.0.0.1");
  assert.deepEqual([r.status, r.body.stage, checked], [200, "preparing", 1], "at the PC itself, as the installer page asks");
  assert.equal((await call("POST", "/setup/v1/start-over", "127.0.0.1")).status, 200);
  assert.equal(cancelled, 1);
});

// before, a PC working on its own database let any good login read its status while that database did not answer (a restart for
// PostgreSQL's fixes). Example: Omar, switched off at 6 pm with a login until 5 am, read the PC's network cards and unsent changes at 9 pm.
// It is told DATABASE_AWAY, never LOGIN_AGAIN: before, the owner on Settings → Shop PC was offered "Log in" while PostgreSQL restarted.
test("the status on a PC that works on its own database: a database that does not answer lets nobody in and says so", async (t) => {
  // a real database connection to a port where nothing answers, as while PostgreSQL restarts: the PC's own staff check
  // (staff-now.ts) meets the real refusal, never a pretend answer (NO DUMMY DATA RULE). An active person reading the status and
  // one switched off being refused are proven with real staff rows in server.int.test.ts ("a waiter switched off ...")
  const away = openDatabase("postgres://fasolya_server@127.0.0.1:9/fasolya");
  t.after(() => away.close());
  const handlerWith = (deps: Partial<Parameters<typeof createHandler>[0]>) => createHandler({ db: away, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: { status: () => ({ stage: "ready", slug: "riva", asked_by: "waiter", problem: null }), check: async () => undefined } as never,
    identity: () => ({ slug: "riva", type: "restaurant", ready: true, mode: "local" }), ...deps });
  const now = Math.floor(Date.now() / 1000);
  const token = await signJwt({ sub: "s", role: "authenticated", id_business: 1, id_staff: 7, iat: now, exp: now + 3600 }, "k");
  const call = (handler: ReturnType<typeof createHandler>, method = "GET", url = "/setup/v1/status") => new Promise<{ status: number; body: Record<string, unknown> }>((resolve) => {
    const req = Object.assign(Readable.from([]), { method, url,
      headers: { host: "riva.local.fasolya.com", authorization: `Bearer ${token}` }, socket: { remoteAddress: "192.168.1.50" } });
    let status = 0;
    const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: (b: string) => resolve({ status, body: JSON.parse(b) }) };
    void handler(req as never, res as never);
  });
  const restarting = handlerWith({});
  let r = await call(restarting);
  assert.deepEqual([r.status, r.body.code, r.body.asked_by], [500, "DATABASE_AWAY", undefined], "the database restarts: nothing of the status, and why");
  r = await call(restarting, "POST", "/setup/v1/check");
  assert.deepEqual([r.status, r.body.code], [500, "DATABASE_AWAY"], "Check now the same");
  // the one stand-in: a failure nobody foresaw cannot be made happen for real; it lets nobody in either, and never says "log in
  // again", which signs the tablet out (a busy database's time-out is proven for real in server.int.test.ts)
  const broken = handlerWith({ staffNow: async () => { throw new Error("something nobody foresaw"); } });
  r = await call(broken);
  assert.deepEqual([r.status, r.body.code, r.body.asked_by], [500, "DATABASE_AWAY", undefined], "any other failure lets nobody in, and keeps the login");
});

// before, any web page open on the shop PC could press the setup page's buttons: it asks from this computer too, with no login.
// Example: an ad on a news page Riva reads at the counter picks the PC's hidden WSL card, and every tablet shows "server offline"
test("the setup buttons: only the setup page itself, never another web page open on the PC", async () => {
  let checked = 0, cancelled = 0, chosen = 0, updated = 0;
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: { check: async () => { checked++; }, startOver: () => { cancelled++; }, ask: async () => undefined,
      status: () => ({ stage: "approved", slug: "riva", asked_by: "waiter", problem: null }) } as never,
    network: { choose: () => { chosen++; return true; }, status: () => null } as never,
    updates: { status: () => ({}), updateNow: () => { updated++; return true; } } as never,
    identity: () => ({ slug: "riva", type: "restaurant", ready: false }) });
  const call = (path: string, origin?: string) => new Promise<number>((resolve) => {
    const body = path.endsWith("network") ? [Buffer.from(JSON.stringify({ card: "WSL" }))] : [];
    const req = Object.assign(Readable.from(body), { method: "POST", url: path,
      headers: { host: "localhost:3400", "content-type": "text/plain", ...(origin === undefined ? {} : { origin }) }, socket: { remoteAddress: "127.0.0.1" } });
    let status = 0;
    const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: () => resolve(status) };
    void handler(req as never, res as never);
  });
  const doors = ["/setup/v1/check", "/setup/v1/start-over", "/setup/v1/network", "/setup/v1/update-now", "/setup/v1/ask", "/setup/v1/start-again", "/setup/v1/sign-out"];
  for (const path of doors) {
    for (const origin of ["https://news.example", "null", "http://localhost:9999", "garbage"]) {
      assert.equal(await call(path, origin), 403, `${path} from ${origin}`);
    }
  }
  assert.deepEqual([checked, cancelled, chosen, updated], [0, 0, 0, 0], "nothing done");
  assert.equal(await call("/setup/v1/check", "http://localhost:3400"), 200, "the setup page itself");
  assert.equal(await call("/setup/v1/network", "http://localhost:3400"), 200);
  assert.equal(await call("/setup/v1/start-over"), 200, "a program on this PC that sends no page (no Origin)");
  assert.deepEqual([checked, cancelled, chosen], [1, 1, 1]);
});

// before, a web page could point its own name at the PC after it loaded ("DNS rebinding"): its Origin and Host then matched,
// and from the PC's own browser it counted as "on this computer", with no login. Example: an ad on a news page Riva reads at
// the counter read the network cards, picked the hidden WSL one, and every tablet showed "server offline"
test("the setup calls answer only at the PC's own names: a page that points its own name at the PC is refused", async () => {
  let checked = 0, cancelled = 0, chosen = 0, updated = 0, asked = 0;
  const make = (door?: boolean) => createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: { check: async () => { checked++; }, startOver: () => { cancelled++; }, ask: async () => { asked++; },
      startAgain: async () => { asked++; }, status: () => ({ stage: "approved", slug: "riva", asked_by: "waiter", problem: null }) } as never,
    network: { choose: () => { chosen++; return true; }, status: () => ({ cards: [{ name: "WSL" }], address: "192.168.1.20" }) } as never,
    updates: { status: () => ({}), updateNow: () => { updated++; return true; } } as never,
    emergency: () => ({ name: "riva-fasolya-2.local", address: "192.168.1.20", state: "open" }),
    identity: () => ({ slug: "riva", type: "restaurant", ready: false }), ...(door ? { door: { open: () => true } } : {}) });
  const handler = make(), doorHandler = make(true);
  const call = (h: typeof handler, method: string, path: string, host: string | undefined, from = "127.0.0.1") =>
    new Promise<{ status: number; body: Record<string, unknown> }>((resolve) => {
      const body = method === "POST" ? [Buffer.from(JSON.stringify({ card: "WSL", slug: "riva", username: "a", password: "b" }))] : [];
      const origin = host ? { origin: `http://${host}` } : {};
      const req = Object.assign(Readable.from(body), { method, url: path,
        headers: { ...(host === undefined ? {} : { host }), "content-type": "application/json", ...origin }, socket: { remoteAddress: from } });
      let status = 0;
      const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: (b: string) => resolve({ status, body: JSON.parse(b) }) };
      void h(req as never, res as never);
    });
  const doors: [string, string][] = [["GET", "/setup/v1/status"], ["GET", "/setup/v1/updates"], ["POST", "/setup/v1/check"],
    ["POST", "/setup/v1/start-over"], ["POST", "/setup/v1/network"], ["POST", "/setup/v1/update-now"], ["POST", "/setup/v1/ask"],
    ["POST", "/setup/v1/start-again"], ["POST", "/setup/v1/sign-out"]];
  for (const host of ["news.example:3400", "news.example", "127.0.0.2:3400", "riva.local.fasolya.com.news.example", "", undefined]) {
    for (const [method, path] of doors) for (const h of [handler, doorHandler]) {
      const r = await call(h, method, path, host);
      assert.deepEqual([r.status, r.body.code, r.body.network, r.body.asked_by], [403, "OTHER_PAGE", undefined, undefined], `${method} ${path} at ${host}`);
    }
  }
  assert.deepEqual([checked, cancelled, chosen, updated, asked], [0, 0, 0, 0, 0], "nothing done, nothing read");
  // the PC's own browser at a name that means this computer: still the installer's page, with no login
  for (const host of ["localhost:3400", "127.0.0.1:3400", "[::1]:3400", "riva.local.localhost:3400"]) {
    assert.equal((await call(handler, "GET", "/setup/v1/status", host)).status, 200, host);
  }
  assert.equal((await call(handler, "GET", "/setup/v1/status", "localhost:3400", "::1")).status, 200, "over IPv6");
  // the shop's own names: a login is needed from there, as before (never "on this computer", even from the PC itself)
  assert.equal((await call(handler, "GET", "/setup/v1/status", "riva.local.fasolya.com", "127.0.0.1")).status, 401, "the shop's name");
  assert.equal((await call(handler, "POST", "/setup/v1/network", "riva.local.fasolya.com", "127.0.0.1")).body.code, "LOGIN_AGAIN");
  assert.equal(chosen, 0, "the shop's name is not this computer");
  // the emergency door, while open: its announced name and the PC's address are its own names
  for (const host of ["riva-fasolya-2.local", "192.168.1.20", "192.168.1.20:80"]) {
    assert.equal((await call(doorHandler, "GET", "/setup/v1/status", host, "192.168.1.50")).status, 200, host);
  }
  assert.equal((await call(doorHandler, "GET", "/setup/v1/status", "192.168.1.99", "192.168.1.50")).status, 403, "another address");
  // before, a name written with the dot it may end with was another site's: a waiter's old bookmark got OTHER_PAGE on every button
  assert.equal((await call(handler, "GET", "/setup/v1/status", "Riva.Local.Fasolya.com.", "192.168.1.50")).status, 401, "the shop's name with its dot: a login, as without");
  assert.equal((await call(doorHandler, "GET", "/setup/v1/status", "riva-fasolya-2.local.", "192.168.1.50")).status, 200, "the announced name with its dot");
  assert.equal((await call(handler, "GET", "/setup/v1/status", "localhost.:3400")).status, 200, "this computer with its dot");
  assert.equal((await call(handler, "POST", "/setup/v1/check", "localhost.:3400")).status, 200, "its own page asks with the same name");
  assert.equal((await call(handler, "GET", "/setup/v1/status", "riva.local.fasolya.com..")).status, 403, "two dots are not a name");
});

// before, a request over 1 MB was cut off before its answer was sent: the tablet saw a broken connection and said "no connection",
// not "too large". Example: Riva adds a 1.3 MB photo; "Try again" fails five times and she thinks the Wi-Fi is down
test("a request too large: the tablet is told so, never a broken connection; the next one is answered", async (t) => {
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: { ask: async () => undefined, status: () => ({ stage: "unpaired", slug: null, asked_by: null, problem: null }) } as never,
    identity: () => ({ slug: null, type: null, ready: false }) });
  const server = createServer((req, res) => { void handler(req, res); });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  t.after(() => new Promise<void>((r) => server.close(() => r())));
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const r = await fetch(`${url}/setup/v1/ask`, { method: "POST", body: new Uint8Array(2 * 1024 * 1024) });
  assert.equal(r.status, 413);
  assert.equal(((await r.json()) as { code: string }).code, "PGRST100");
  assert.equal((await fetch(`${url}/setup/v1/ask`, { method: "POST", body: "{}" })).status, 400, "the next one is answered");
});

// before, the rest of a request too large was read and dropped until it ended, up to 5 minutes. Example: someone on Riva's Wi-Fi
// sent endless uploads on 50 connections, and every tablet's order took seconds to send
test("an upload that never ends: answered too large, then its connection is closed, never read to its end", async (t) => {
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: { ask: async () => undefined, status: () => ({ stage: "unpaired", slug: null, asked_by: null, problem: null }) } as never,
    identity: () => ({ slug: null, type: null, ready: false }) });
  const server = createServer((req, res) => { void handler(req, res); });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  t.after(() => new Promise<void>((r) => { server.closeAllConnections(); server.close(() => r()); }));
  const port = (server.address() as AddressInfo).port;
  const { answer, closed } = await endlessUpload(port, "/setup/v1/ask");
  assert.match(answer, /^HTTP\/1.1 413 [\s\S]*PGRST100/, "told so");
  assert.ok(closed, "the connection is closed, not read for minutes");
  assert.equal((await fetch(`http://127.0.0.1:${port}/setup/v1/ask`, { method: "POST", body: "{}" })).status, 400, "the next one is answered");
});

test("hybrid PC refuses cloud-signed tokens, and refuses /rest, /storage and /orders before it is ready", async () => {
  const localKey = "local-key-".padEnd(48, "l"), cloudKey = "cloud-key-".padEnd(48, "c");
  const now = Math.floor(Date.now() / 1000);
  const localTok = await signJwt({ sub: "s", role: "authenticated", id_business: 1, id_staff: 7, iat: now, exp: now + 3600 }, localKey);
  const cloudTok = await signJwt({ sub: "s", role: "authenticated", id_business: 1, id_staff: 7, iat: now, exp: now + 3600 }, cloudKey);
  let state: { ready: boolean; mode?: "local" | "cloud" } = { ready: false, mode: "local" };
  let dbTouched = 0;
  const handler = createHandler({
    db: { asLogin: async () => { dbTouched++; return { rows: [{ body: "[]" }] }; } } as never,
    catalog: {} as never, key: localKey, appDir: "/nonexistent",
    photos: { store: { read: () => null, businessOf: () => 1, has: () => false } } as never,
    orders: { conflicts: async () => [] } as never,
    setup: { status: () => ({ stage: state.ready ? "ready" : "preparing", slug: "riva", asked_by: null, problem: null }) } as never,
    cloud: { url: "https://cloud.example", key: "pk", verify: (tok, n) => verifyJwt(tok, cloudKey, n) },
    identity: () => ({ slug: "riva", type: "restaurant", ...state }),
  });
  const call = (method: string, url: string, tok?: string) => new Promise<{ status: number; body: Record<string, unknown> }>((resolve) => {
    const req = Object.assign(Readable.from(method === "POST" ? [Buffer.from("{}")] : []), {
      method, url,
      headers: { host: "riva.local.fasolya.com", ...(tok ? { authorization: `Bearer ${tok}` } : {}), "content-type": "application/json" },
      socket: { remoteAddress: "192.168.1.50" },
    });
    let status = 0;
    const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: (b: string) => resolve({ status, body: JSON.parse(b) }) };
    void handler(req as never, res as never);
  });

  // while not ready (preparing): /rest, /storage and /orders are refused with 409 SHOP_PC_NOT_READY, even with a local or cloud token
  for (const [method, path] of [["GET", "/rest/v1/place?select=id"], ["POST", "/rest/v1/rpc/open_bill"],
    ["GET", "/storage/v1/object/public/products/1/products/1/1.webp"], ["GET", "/orders/v1/conflicts"]] as const) {
    for (const tok of [localTok, cloudTok]) {
      const r = await call(method, path, tok);
      assert.deepEqual([r.status, r.body.code], [409, "SHOP_PC_NOT_READY"], `${method} ${path} while not ready`);
    }
  }
  assert.equal(dbTouched, 0, "database never touched while preparing");

  // once ready in hybrid mode: cloud token is refused everywhere (401 LOGIN_AGAIN)
  state = { ready: true, mode: "local" };
  for (const [method, path] of [["GET", "/rest/v1/place?select=id"], ["POST", "/rest/v1/rpc/open_bill"],
    ["GET", "/orders/v1/conflicts"], ["GET", "/setup/v1/status"]] as const) {
    const r = await call(method, path, cloudTok);
    assert.deepEqual([r.status, r.body.code], [401, "LOGIN_AGAIN"], `${method} ${path} rejects cloud token in hybrid mode`);
  }
  assert.equal(dbTouched, 0, "cloud token never reached the local database in hybrid mode");
});

test("sign out on lifecycle: checks unsent changes in hybrid, works in cloud and closed, and calls onSignOut", async () => {
  let signedOut = 0;
  const hybrid = setup("ready", 4, "hybrid", { onSignOut: () => { signedOut++; } });
  assert.deepEqual(hybrid.life.status().sign_out, { unsent: null, hybrid: true, needs_login: true, local_copy: true });
  assert.equal(await code(hybrid.life.signOut({ username: "owner", password: "Right#2026", confirm: false, here: true })), "UNSENT_CHANGES");
  assert.deepEqual(hybrid.calls, []);
  assert.equal(await code(hybrid.life.signOut({ username: "owner", password: "Right#2026", confirm: true, here: true })), "ok");
  assert.deepEqual([hybrid.calls, signedOut], [["signout:owner"], 1]);
  await hybrid.life.stop();

  const cloudPc = setup("approved", 0, "cloud", { onSignOut: () => { signedOut++; } });
  assert.deepEqual(cloudPc.life.status().sign_out, { unsent: 0, hybrid: false, needs_login: true, local_copy: false });
  assert.equal(await code(cloudPc.life.signOut({ username: "owner", password: "Right#2026", confirm: false, here: true })), "ok");
  assert.deepEqual([cloudPc.calls, signedOut], [["signout:owner"], 2]);
  await cloudPc.life.stop();

  const disconnectedCloud = setup("replaced", 0, "cloud");
  assert.deepEqual(disconnectedCloud.life.status().sign_out, { unsent: 0, hybrid: false, needs_login: true, local_copy: false });
  await disconnectedCloud.life.stop();

  const unpaired = setup("unpaired", 0, "cloud");
  assert.equal(unpaired.life.status().sign_out, null);
  assert.equal(await code(unpaired.life.signOut({ username: "owner", password: "Right#2026", confirm: false, here: true })), "INVALID_VALUE");
  await unpaired.life.stop();
});

test("POST /setup/v1/sign-out: validates input; closed business signs out only on this PC itself", async () => {
  let stage = "approved", signedOut = 0;
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: {
      status: () => ({ stage, slug: "riva", asked_by: null, asked_at: null, progress: null, problem: null, move: null, photos: null, start_again: null,
        sign_out: stage === "unpaired" ? null : { unsent: 0, hybrid: false, needs_login: stage !== "closed" } }),
      signOut: async () => { signedOut++; stage = "unpaired"; },
    } as never,
    identity: () => ({ slug: "riva", type: "restaurant", ready: false }) });
  const call = (method: string, path: string, body: unknown, host: string, from: string) =>
    new Promise<{ status: number; body: Record<string, unknown> }>((resolve) => {
      const req = Object.assign(Readable.from(body === undefined ? [] : [Buffer.from(typeof body === "string" ? body : JSON.stringify(body))]), {
        method, url: path, headers: { host, "content-type": "application/json" }, socket: { remoteAddress: from } });
      let status = 0;
      const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: (b: string) => resolve({ status, body: JSON.parse(b) }) };
      void handler(req as never, res as never);
    });

  // malformed input refused
  for (const bad of ["[]", {}, { username: " ", password: "x" }, { username: "a", password: "" }, { username: 1, password: "x" }]) {
    const r = await call("POST", "/setup/v1/sign-out", bad, "localhost:3400", "127.0.0.1");
    assert.deepEqual([r.status, r.body.code], [400, "INVALID_VALUE"]);
  }
  assert.equal(signedOut, 0);

  // closed business: remote tablet refused OWNER_ONLY; at PC itself succeeds with no password
  stage = "closed";
  const remote = await call("POST", "/setup/v1/sign-out", {}, "riva.local.fasolya.com", "192.168.1.50");
  assert.deepEqual([remote.status, remote.body.code], [403, "OWNER_ONLY"]);
  const local = await call("POST", "/setup/v1/sign-out", {}, "localhost:3400", "127.0.0.1");
  assert.deepEqual([local.status, local.body.stage, signedOut], [200, "unpaired", 1]);
});

test("lifecycle.clockTrusted() wakes hourly jobs once the PC's clock is verified", async (t) => {
  let trusted = false;
  const { life, rpcs } = setup("ready", 0, "hybrid", {
    logCopied: async () => true,
    startSync: () => ({ wake: () => undefined, move: () => null, stop: async () => undefined }),
    clockTrusted: () => trusted,
  });
  t.after(() => life.stop());
  for (let i = 0; i < 40 && !rpcs.includes("list_deleted_customers"); i++) await new Promise((r) => setTimeout(r, 10));
  const before = rpcs.filter((x) => x === "list_deleted_customers").length;
  assert.ok(before >= 1, "initial hourly round ran step 3");
  trusted = true;
  life.clockTrusted();
  for (let i = 0; i < 40 && rpcs.filter((x) => x === "list_deleted_customers").length <= before; i++) await new Promise((r) => setTimeout(r, 10));
  assert.ok(rpcs.filter((x) => x === "list_deleted_customers").length > before, "clockTrusted() triggered a fresh hourly round");
});
