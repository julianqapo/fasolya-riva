// shop-pc/server/src/lifecycle.test.ts — TRYING HYBRID AGAIN's guard on the PC (lifecycle.ts): only a PC switched off (or
// whose business moved back to the cloud, or whose copy was refused as LOCAL_NOT_EMPTY) may start again, and changes that never reached the cloud are erased only once
// the owner confirmed it (UNSENT_CHANGES until then). A pretend pairing and database: nothing is emptied here. Also: a finished copy ends the cloud's switch (hybrid_started) before the PC is ready; a login to the cloud it could not renew is asked for again within a minute.
import { test } from "node:test";
import assert from "node:assert/strict";
import { startLifecycle } from "./lifecycle.ts";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Readable } from "node:stream";
import { createHandler } from "./server.ts";
import { createPairing, PairingError, type Pairing } from "./pairing.ts";
import type { Database } from "./db.ts";
import type { Cloud } from "./cloud.ts";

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

function setup(stage: string, unsent: number, syncType = "hybrid", more: { switchTo?: string | null; download?: () => Promise<{ rows: number; logMaxId: number }> } = {}) {
  const calls: string[] = [];
  const pairing = {
    stage: () => stage, state: () => ({ switch_requested_to: more.switchTo ?? null, sync_type: syncType, id_local_server: "pc" }),
    identity: () => ({ slug: "riva", type: "restaurant", id_business: 1 }),
    renew: async () => false, markReady: () => { calls.push("ready"); stage = "ready"; }, markReplaced: () => undefined,
    startAgain: async (u: string) => { calls.push(u); },
  } as unknown as Pairing;
  const { db, cloud, watched, rpcs } = pretend(unsent);
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud, syncCloud: cloud, onReady: () => undefined, log: () => undefined,
    zone: async () => "Asia/Baghdad",
    download: more.download as never });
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
  assert.ok(rpcs.includes("push_system_errors"), "its own error rows reach the developer (its certificate not renewed)");
  assert.ok(!rpcs.includes("list_deleted_customers"), "the cloud does its own hourly jobs (hourly.ts)");
  assert.deepEqual(watched.sort(), ["business_sync", "reservation", "reservation_order", "reservation_order_pending"], "one subscription per table, for the whole PC");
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

test("the move: a PC holding another business's data may be emptied by the owner (Start again on this PC)", async () => {
  const { life, calls } = setup("preparing", 0, "hybrid", { switchTo: "hybrid",
    download: async () => { const { DownloadError } = await import("./download.ts"); throw new DownloadError("LOCAL_NOT_EMPTY", "another business"); } });
  await settle();
  assert.equal(life.status().problem, "LOCAL_NOT_EMPTY");
  assert.ok(life.status().start_again, "the setup page offers Start again on this PC");
  assert.equal(await code(life.startAgain("owner", "Right#2026", false)), "ok");
  assert.ok(calls.includes("owner"), "emptied with the owner's login");
  await life.stop();
});

// before, a PC whose login ran out waited 30 minutes after one try that failed (a PC ready before the router after a day
// off), and app orders reached no tablet until then
test("the PC's login to the cloud ran out and the internet is down at the start: renewed within a minute of its return", async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-life-"));
  const now = 1_800_000_000;
  writeFileSync(join(dir, "pairing.json"), JSON.stringify({ id_local_server: "pc", slug: "riva", paired: true, id_business: 1, type: "restaurant",
    sync_type: "hybrid", local_ready: true, expires_at: now - 3600 }));
  let online = false, asked = 0;
  const pairing = createPairing({ dataDir: dir, cloudUrl: "http://cloud.test", cloudKey: "k", now: () => now, fetch: async () => {
    asked++;
    if (!online) throw new TypeError("fetch failed");
    return new Response(JSON.stringify({ server_token: "new.login.1", sync_token: "new.sync.1", expires_at: now + 86400, id_business: 1, type: "restaurant",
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
  assert.equal(readFileSync(join(dir, "cloud-token"), "utf8"), "new.login.1", "a minute later it has its new login");
  assert.equal(life.status().problem, null);
  await pass(60_000);
  assert.equal(asked, 2, "then it is back to its half hour");
  t.mock.timers.reset();
  await life.stop();
  rmSync(dir, { recursive: true, force: true });
});

// before, the end of the login was judged once with the wrong time: a PC that started in 2020 kept a login that had run out
test("the PC's clock was years behind and is set right: its run-out login to the cloud is renewed at once", async (t) => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-life-"));
  const real = 1_800_000_000;
  let now = real - 6 * 365 * 86400, asked = 0;
  writeFileSync(join(dir, "pairing.json"), JSON.stringify({ id_local_server: "pc", slug: "riva", paired: true, id_business: 1, type: "restaurant",
    sync_type: "hybrid", local_ready: true, expires_at: real - 3600 }));
  const pairing = createPairing({ dataDir: dir, cloudUrl: "http://cloud.test", cloudKey: "k", now: () => now, fetch: async () => {
    asked++;
    return new Response(JSON.stringify({ server_token: "new.login.1", sync_token: "new.sync.1", expires_at: real + 86400, id_business: 1, type: "restaurant",
      sync_type: "hybrid", switch_requested_to: null }), { status: 200 });
  } });
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const settled = () => new Promise((r) => setImmediate(() => setImmediate(r)));
  const { db, cloud } = pretend(0);
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "postgres://nobody@127.0.0.1:1/none", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud, syncCloud: cloud,
    onReady: () => undefined, log: () => undefined, zone: async () => null });
  await settled();
  assert.equal(asked, 0, "in 2020 the login looks good for years");
  now = real;
  life.clockChanged();
  await settled();
  assert.equal(readFileSync(join(dir, "cloud-token"), "utf8"), "new.login.1", "the clock is right: renewed without waiting half an hour");
  t.mock.timers.reset();
  await life.stop();
  rmSync(dir, { recursive: true, force: true });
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

// the owner's switch (owner, 2026-12-02): heard live, never asked for every 15 seconds. The cloud's answers come from `answer`,
// so each test says what the owner did; `asked` counts the requests the PC made
async function cloudPc(t: { mock: { timers: { enable(o: { apis: "setTimeout"[] }): void; tick(ms: number): void; reset(): void } } }) {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-life-"));
  const now = 1_800_000_000;
  writeFileSync(join(dir, "pairing.json"), JSON.stringify({ id_local_server: "pc", slug: "riva", paired: true, id_business: 1, type: "restaurant",
    sync_type: "cloud", local_ready: false, expires_at: now + 86400 }));
  const st = { switched: false, online: true, asked: 0, hold: null as Promise<void> | null };
  const pairing = createPairing({ dataDir: dir, cloudUrl: "http://cloud.test", cloudKey: "k", now: () => now, fetch: async () => {
    st.asked++;
    if (!st.online) throw new TypeError("fetch failed");
    const answer = JSON.stringify({ server_token: "a.1", sync_token: "a.2", expires_at: now + 86400, id_business: 1, type: "restaurant",
      sync_type: "cloud", switch_requested_to: st.switched ? "hybrid" : null });
    if (st.hold) await st.hold;
    return new Response(answer, { status: 200 });
  } });
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { db, cloud } = pretend(0);
  let tell = () => {}, reconnect = () => {};
  const live = { ...cloud, watch: (table: string, onChange: () => void, onConnected: () => void) => {
    if (table === "business_sync") { tell = onChange; reconnect = onConnected; }
    return () => undefined;
  } } as unknown as Cloud;
  const settled = async () => { for (let i = 0; i < 5; i++) await new Promise((r) => setImmediate(r)); };
  // the copy never ends here: the test is over once it begins
  const life = startLifecycle({ send: async () => undefined, db, dbUrl: "", adminUrl: "postgres://nobody@127.0.0.1:1/none", migrationsDir: "", pairing, cloud: live, syncCloud: live, onReady: () => undefined,
    log: () => undefined, zone: async () => null, download: (() => new Promise(() => undefined)) as never });
  await settled();
  return { st, life, settled, tell: () => tell(), reconnect: () => reconnect(), pass: async (ms: number) => { t.mock.timers.tick(ms); await settled(); },
    end: async () => { t.mock.timers.reset(); await life.stop(); rmSync(dir, { recursive: true, force: true }); } };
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

test("Check now over the setup page's own address: a POST without a login; it answers where the PC stands then", async () => {
  let checked = 0;
  const handler = createHandler({ db: {} as never, catalog: {} as never, key: "k", appDir: "/nonexistent",
    setup: { check: async () => { checked++; }, status: () => ({ stage: checked ? "preparing" : "approved", slug: "riva", problem: null }) } as never,
    identity: () => ({ slug: "riva", type: "restaurant", ready: true }) });
  const call = (method: string) => new Promise<{ status: number; stage?: string }>((resolve) => {
    const req = Object.assign(Readable.from([]), { method, url: "/setup/v1/check", headers: { host: "riva.local.fasolya.com" }, socket: { remoteAddress: "192.168.1.50" } });
    let status = 0;
    const res = { writeHead: (s: number) => { status = s; return res; }, setHeader: () => res, end: (b: string) => resolve({ status, stage: JSON.parse(b).stage }) };
    void handler(req as never, res as never);
  });
  assert.notEqual((await call("GET")).status, 200, "a link or a picture on another page cannot set it off");
  assert.equal(checked, 0);
  const r = await call("POST");
  assert.deepEqual([r.status, r.stage, checked], [200, "preparing", 1]);
});
