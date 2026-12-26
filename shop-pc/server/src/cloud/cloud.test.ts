// shop-pc/server/src/cloud/cloud.test.ts — the shop PC's cloud connection (cloud.ts) against a pretend cloud on this computer:
// it sends the device token and the publishable key, and turns every way a call can
// fail into its own code (CLEAR ERRORS): not paired, login refused, unreachable, and the cloud's own codes.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server, type IncomingMessage } from "node:http";
import { readFileSync, readdirSync } from "node:fs";
import { WebSocketServer } from "ws";
import { createCloud, createCloudReauth, CloudError } from "./cloud.ts";

let server: Server, url = "", seen: IncomingMessage[] = [];
let answer: (req: IncomingMessage) => [number, string] = () => [200, "[]"];
const TOKEN = "header.claims.sig";

before(async () => {
  server = createServer((req, res) => { seen.push(req); const [s, b] = answer(req); res.writeHead(s, { "content-type": "application/json", "content-range": "0-0/1" }).end(b); });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  url = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
});
after(() => { server.close(); });

const cloudWith = (token: string | null, business: number | null = 7) =>
  createCloud({ url, key: "publishable-key", token: () => token, business: () => business });
const code = async (p: Promise<unknown>) => { try { await p; return "ok"; } catch (e) { return e instanceof CloudError ? e.code : String(e); } };

test("reads and calls as the device token, with the publishable key", async () => {
  const cloud = cloudWith(TOKEN);
  assert.equal(cloud.businessId(), 7);
  seen = [];
  const r = await cloud.read("reservation_order_pending", new URLSearchParams({ select: "id", status: "eq.pending" }), { prefer: "count=exact" });
  assert.deepEqual(r, { status: 200, contentRange: "0-0/1", body: "[]" });
  assert.equal(seen[0].url, "/rest/v1/reservation_order_pending?select=id&status=eq.pending");
  assert.equal(seen[0].headers.authorization, `Bearer ${TOKEN}`);
  assert.equal(seen[0].headers.apikey, "publishable-key");
  assert.equal(seen[0].headers.prefer, "count=exact");
  answer = () => [200, '[{"id":1,"status":"approved"}]'];
  assert.deepEqual(await cloud.rpc("set_pending_order_status", { p_items: [] }), [{ id: 1, status: "approved" }]);
  assert.equal(seen[1].method, "POST");
  assert.equal(seen[1].url, "/rest/v1/rpc/set_pending_order_status");
});

test("every way it fails has its own code", async () => {
  assert.equal(await code(cloudWith(null, null).rpc("x", {})), "CLOUD_NOT_PAIRED");
  // a hybrid PC restarted while the internet is down knows its business and has no login yet: never "the owner approves it first"
  assert.equal(await code(cloudWith(null).read("customer", new URLSearchParams())), "CLOUD_UNREACHABLE");
  const cloud = cloudWith(TOKEN);
  answer = () => [400, JSON.stringify({ code: "P0001", message: "replaced", details: JSON.stringify({ code: "SERVER_REPLACED" }) })];
  assert.equal(await code(cloud.rpc("set_pending_order_status", {})), "SERVER_REPLACED", "the cloud's own code");
  answer = () => [401, JSON.stringify({ code: "PGRST301", message: "JWT expired" })];
  assert.equal(await code(cloud.rpc("set_pending_order_status", {})), "CLOUD_LOGIN_REFUSED", "never LOGIN_AGAIN: that would sign the tablet out");
  answer = () => [503, JSON.stringify({ code: "P0001", message: "x", details: JSON.stringify({ code: "SERVER_REPLACED" }) })];
  await assert.rejects(cloud.rpc("x", {}), (e: CloudError) => e.code === "SERVER_REPLACED" && e.status === 502, "a cloud 503 reaches the tablet as 502");
  answer = () => [502, "<html>bad gateway</html>"];
  assert.equal(await code(cloud.read("customer", new URLSearchParams())), "CLOUD_UNREACHABLE");
  // the cloud's time limit cut the call off: the tablet hears CLOUD_UNREACHABLE as before; only it is marked timedOut
  answer = () => [500, JSON.stringify({ code: "57014", message: "canceling statement due to statement timeout", details: null })];
  await assert.rejects(cloud.rpc("apply_sync_batch", {}), (e: CloudError) => e.code === "CLOUD_UNREACHABLE" && e.timedOut && e.status === 502,
    "a statement timeout is marked, so the sync worker sends fewer rows");
  answer = () => [500, JSON.stringify({ code: "XX000", message: "something else broke" })];
  await assert.rejects(cloud.rpc("apply_sync_batch", {}), (e: CloudError) => e.code === "CLOUD_UNREACHABLE" && !e.timedOut,
    "any other failure is never taken for a timeout");
  answer = () => [400, JSON.stringify({ code: "P0001", message: "x", details: JSON.stringify({ code: "SYNC_ROW_FAILED", id: 5 }) })];
  await assert.rejects(cloud.rpc("apply_sync_batch", {}), (e: CloudError) => e.code === "SYNC_ROW_FAILED" && !e.timedOut,
    "a row the cloud refused is never taken for a timeout");
  const gone = createCloud({ url: "http://127.0.0.1:9", key: "k", token: () => TOKEN, business: () => 7 });
  assert.equal(await code(gone.read("customer", new URLSearchParams())), "CLOUD_UNREACHABLE", "no answer at all");
});

test("GUARD: the PC never answers 503 or 520, which Supabase's client retries while the screen hangs on loading", () => {
  for (const f of ["cloud/cloud.ts", "cloud/orders.ts", "tablets/server.ts"]) {
    const src = readFileSync(new URL(`../${f}`, import.meta.url), "utf8").replace(/\/\/.*$/gm, "").replace(/\/\*[\s\S]*?\*\//g, "");
    assert.doesNotMatch(src, /\b(503|520)\b/, f);
  }
});

/** The clock a hundred times faster (the real limits, 12 seconds in 120 ms), and a cloud that answers after `ms`. */
const slowCloud = (t: { mock: { method: (o: object, m: "timeout", f: (ms: number) => AbortSignal) => unknown } }, ms: number) => {
  const real = AbortSignal.timeout.bind(AbortSignal);
  t.mock.method(AbortSignal, "timeout", (n: number) => real(n / 100));
  return createCloud({ url, key: "k", token: () => TOKEN, business: () => 7, fetch: ((u: string, init: RequestInit) => new Promise<Response>((resolve, reject) => {
    const timer = setTimeout(() => resolve(new Response('{"applied":200}')), ms / 100);
    init.signal!.addEventListener("abort", () => { clearTimeout(timer); reject(init.signal!.reason); });
  })) as typeof fetch });
};

test("weak internet: a batch that needs 12 seconds arrives; a tablet's call still hears no after 8; nothing waits past a minute", async (t) => {
  const cloud = slowCloud(t, 12_000);
  assert.deepEqual(await cloud.rpc("apply_sync_batch", { p_rows: [] }, {}), { applied: 200 }, "before: cut off at 8 seconds, every try");
  assert.equal(await code(cloud.rpc("set_pending_order_status", {})), "CLOUD_UNREACHABLE", "a waiting tablet is told in time");
  assert.equal(await code(slowCloud(t, 12_000_000).rpc("apply_sync_batch", {}, {})), "CLOUD_UNREACHABLE", "a dead line still ends");
});

// before, a batch too slow for weak internet was cut off after a minute and sent again whole, forever: it looked like no internet
test("this PC's own wait running out is marked timedOut, so the sync halves; no internet and stopping the PC never are", async (t) => {
  await assert.rejects(slowCloud(t, 12_000_000).rpc("apply_sync_batch", {}, {}), (e: CloudError) => e.code === "CLOUD_UNREACHABLE" && e.timedOut,
    "connected, the answer not in after a minute: too slow, not gone");
  // the answer starts but its body does not finish within the minute: the same (the clock is already 100 times faster, slowCloud)
  const halfway = createCloud({ url, key: "k", token: () => TOKEN, business: () => 7, fetch: ((u: string, init: RequestInit) => Promise.resolve(new Response(
    new ReadableStream({ start(c) { c.enqueue(new TextEncoder().encode("{")); init.signal!.addEventListener("abort", () => c.error(init.signal!.reason)); } })))) as typeof fetch });
  await assert.rejects(halfway.rpc("apply_sync_batch", {}, {}), (e: CloudError) => e.code === "CLOUD_UNREACHABLE" && e.timedOut, "the answer cut off halfway by the wait");
  const gone = createCloud({ url: "http://127.0.0.1:9", key: "k", token: () => TOKEN, business: () => 7 });
  await assert.rejects(gone.rpc("apply_sync_batch", {}, {}), (e: CloudError) => e.code === "CLOUD_UNREACHABLE" && !e.timedOut, "a refused connection is no internet");
  const nowhere = createCloud({ url, key: "k", token: () => TOKEN, business: () => 7,
    fetch: (() => Promise.reject(new TypeError("fetch failed", { cause: new Error("getaddrinfo ENOTFOUND") }))) as typeof fetch });
  await assert.rejects(nowhere.rpc("apply_sync_batch", {}, {}), (e: CloudError) => !e.timedOut, "a name not found is no internet");
  const quit = new AbortController();
  const hanging = createCloud({ url, key: "k", token: () => TOKEN, business: () => 7, fetch: ((u: string, init: RequestInit) => new Promise((_, reject) => {
    init.signal!.addEventListener("abort", () => reject(init.signal!.reason));
  })) as typeof fetch });
  const going = hanging.rpc("apply_sync_batch", {}, { quit: quit.signal });
  quit.abort();
  await assert.rejects(going, (e: CloudError) => !e.timedOut, "the PC stopping is never taken for a slow line");
});

test("stopping the PC drops a slow batch at once", async () => {
  const quit = new AbortController();
  const cloud = createCloud({ url, key: "k", token: () => TOKEN, business: () => 7, fetch: ((u: string, init: RequestInit) => new Promise((_, reject) => {
    init.signal!.addEventListener("abort", () => reject(init.signal!.reason));
  })) as typeof fetch });
  const t0 = Date.now(), going = code(cloud.rpc("apply_sync_batch", {}, { quit: quit.signal }));
  quit.abort();
  assert.equal(await going, "CLOUD_UNREACHABLE");
  assert.ok(Date.now() - t0 < 1_000);
});

test("the line dropping halfway through an answer is CLOUD_UNREACHABLE, not an unknown failure", async () => {
  const cloud = createCloud({ url, key: "k", token: () => TOKEN, business: () => 7, fetch: (async () => new Response(new ReadableStream({
    start(c) { c.enqueue(new TextEncoder().encode('{"rows":[')); c.error(new TypeError("terminated")); } }))) as typeof fetch });
  assert.equal(await code(cloud.rpc("download_rows", {}, {})), "CLOUD_UNREACHABLE");
});

test("the line dropping halfway through a photo is CLOUD_UNREACHABLE too, so the developer hears of no fault", async () => {
  // a real server that promises 1,000 bytes, sends a few and cuts the line
  const cut = createServer((req, res) => { req.resume(); req.on("end", () => {
    res.writeHead(status, { "content-length": "1000" }); res.write("RIFF", () => setTimeout(() => res.destroy(), 20)); }); });
  let status = 200;
  await new Promise<void>((r) => cut.listen(0, "127.0.0.1", r));
  const cloud = createCloud({ url: `http://127.0.0.1:${(cut.address() as { port: number }).port}`, key: "k", token: () => TOKEN, business: () => 7 });
  try {
    assert.equal(await code(cloud.getPhoto("7/products/1/a.webp")), "CLOUD_UNREACHABLE", "the photo itself");
    status = 500;
    assert.equal(await code(cloud.getPhoto("7/products/1/a.webp")), "CLOUD_UNREACHABLE", "the reason it was refused");
    assert.equal(await code(cloud.putPhoto("7/products/1/a.webp", Buffer.from("x"))), "CLOUD_UNREACHABLE");
    assert.equal(await code(cloud.removePhotos(["7/products/1/a.webp"])), "CLOUD_UNREACHABLE");
    status = 404;
    assert.equal(await cloud.getPhoto("7/products/1/a.webp"), null, "the cloud said it has none: that still counts");
  } finally { cut.close(); }
});

test("GUARD: no cloud call reads an answer without whole()", () => {
  const code = readFileSync(new URL("./cloud.ts", import.meta.url), "utf8");
  assert.deepEqual(code.match(/(?<!whole\()\br\.(text|json|arrayBuffer|blob|bytes)\(\)/g), null);
});

test("GUARD: every cloud call that carries many rows has the long wait, and no other call does", () => {
  const BULK = ["apply_sync_batch", "download_rows", "push_system_errors"];
  const seenCalls = new Set<string>();
  for (const f of readdirSync(new URL("../", import.meta.url), { recursive: true, encoding: "utf8" }).filter((x) => x.endsWith(".ts") && !x.endsWith(".test.ts"))) {
    for (const m of readFileSync(new URL(`../${f}`, import.meta.url), "utf8").matchAll(/\.rpc(?:<.*?>)?\("([a-z_]+)",\s*\{[^{}]*\}(, \{)?/g)) {
      assert.equal(m[2] !== undefined, BULK.includes(m[1]), `${f}: ${m[1]}`);
      seenCalls.add(m[1]);
    }
  }
  for (const b of BULK) assert.ok(seenCalls.has(b), `${b} is found`);
});

// found on the real cloud (2026-12-02): the first join went out before the login was set, the cloud kept the PC as a stranger
// ("anon"), and sent it an empty "something changed" for every business's orders instead of its own
test("live: the PC joins with its own login from the first message, never as a stranger", async () => {
  const joins: { access_token?: string }[] = [];
  const wss = new WebSocketServer({ server });
  wss.on("connection", (ws) => ws.on("message", (d) => {
    const [, , , event, payload] = JSON.parse(String(d)) as [string, string, string, string, { access_token?: string }];
    if (event === "phx_join") joins.push(payload);
  }));
  const stop = cloudWith(TOKEN).watch("reservation", () => undefined, () => undefined);
  for (let i = 0; i < 100 && !joins.length; i++) await new Promise((r) => setTimeout(r, 20));
  stop();
  // stopped before it ever joined: it never does
  cloudWith(TOKEN).watch("reservation", () => undefined, () => undefined)();
  await new Promise((r) => setTimeout(r, 100));
  for (const c of wss.clients) c.terminate();
  wss.close();
  assert.deepEqual(joins.map((j) => j.access_token), [TOKEN]);
});

test("live: a channel the cloud closed itself is joined again, until the PC stops watching", async () => {
  let joins = 0, connected = 0;
  const wss = new WebSocketServer({ server });
  wss.on("connection", (ws) => ws.on("message", (d) => {
    const [joinRef, ref, topic, event, payload] = JSON.parse(String(d)) as [string, string, string, string, { config?: { postgres_changes?: object[] } }];
    if (event !== "phx_join") return;
    ws.send(JSON.stringify([joinRef, ref, topic, "phx_reply", { status: "ok", response: { postgres_changes: (payload.config?.postgres_changes ?? []).map((c, i) => ({ ...c, id: i + 1 })) } }]));
    if (++joins < 3) ws.send(JSON.stringify([joinRef, null, topic, "phx_close", {}]));
  }));
  const stop = createCloud({ url, key: "k", token: () => TOKEN, business: () => 7, rejoinMs: 20 }).watch("reservation_order_pending", () => undefined, () => { connected++; });
  for (let i = 0; i < 100 && connected < 3; i++) await new Promise((r) => setTimeout(r, 20));
  assert.deepEqual([joins, connected], [3, 3], "each time what was missed is read again; before: one join, and no app order came by itself until a restart");
  stop();
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(joins, 3);
  for (const c of wss.clients) c.terminate();
  wss.close();
});

// the logins live in memory (pairing.ts), so a PC restarted while the internet is down has none when its work begins
test("live: a PC without a login yet joins once it has one, and not before", async (t) => {
  const joins: { access_token?: string }[] = [];
  const wss = new WebSocketServer({ server });
  wss.on("connection", (ws) => ws.on("message", (d) => {
    const [, , , event, payload] = JSON.parse(String(d)) as [string, string, string, string, { access_token?: string }];
    if (event === "phx_join") joins.push(payload);
  }));
  let token: string | null = null;
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const stop = createCloud({ url, key: "k", token: () => token, business: () => 7 }).watch("reservation_order_pending", () => undefined, () => undefined);
  t.mock.timers.tick(5_000);
  token = TOKEN;
  assert.equal(joins.length, 0);
  t.mock.timers.tick(5_000);
  t.mock.timers.reset();
  for (let i = 0; i < 100 && !joins.length; i++) await new Promise((r) => setTimeout(r, 20));
  stop();
  for (const c of wss.clients) c.terminate();
  wss.close();
  assert.deepEqual(joins.map((j) => j.access_token), [TOKEN], "before: a PC with no login at the start heard nothing until its next restart");
});

test("CLOUD_LOGIN_REFUSED triggers forced token renewal and retries once across rpc, read, and fn without looping", async () => {
  let token = "old.token", reauths = 0, fetches = 0;
  const fakeFetch = (async (_u: string, init?: RequestInit) => {
    fetches++;
    const auth = (init?.headers as Record<string, string> | undefined)?.authorization;
    if (auth === "Bearer old.token") {
      return new Response(JSON.stringify({ code: "PGRST301", message: "JWT expired" }), { status: 401 });
    }
    return new Response(JSON.stringify({ ok: true }), { status: 200 });
  }) as typeof fetch;
  const cloud = createCloud({
    url: "http://cloud.test", key: "k", token: () => token, business: () => 7, fetch: fakeFetch,
    onAuthRefused: async () => { reauths++; token = "new.token"; return true; },
  });
  assert.deepEqual(await cloud.rpc("apply_sync_batch", { p_rows: [] }, {}), { ok: true });
  assert.deepEqual([reauths, fetches], [1, 2], "rpc renewed once and retried with fresh token");

  token = "old.token"; reauths = 0; fetches = 0;
  const r = await cloud.read("customer", new URLSearchParams());
  assert.equal(r.status, 200);
  assert.deepEqual([reauths, fetches], [1, 2], "read renewed once and retried with fresh token");

  token = "old.token"; reauths = 0; fetches = 0;
  const f = await cloud.fn("shop-pc-dns", {});
  assert.deepEqual(f, { ok: true });
  assert.deepEqual([reauths, fetches], [1, 2], "fn 401 treated as CLOUD_LOGIN_REFUSED, renewed once and retried");

  // shop-pc-dns forwards PostgREST 401 as 401 { code: "NO_PERMISSION" }
  token = "old.token"; reauths = 0; fetches = 0;
  const dnsCloud = createCloud({
    url: "http://cloud.test", key: "k", token: () => token, business: () => 7,
    fetch: (async (_u: string, init?: RequestInit) => {
      fetches++;
      const auth = (init?.headers as Record<string, string> | undefined)?.authorization;
      return auth === "Bearer old.token"
        ? new Response(JSON.stringify({ code: "NO_PERMISSION" }), { status: 401 })
        : new Response(JSON.stringify({ ok: true }), { status: 200 });
    }) as typeof fetch,
    onAuthRefused: async () => { reauths++; token = "new.token"; return true; },
  });
  assert.deepEqual(await dnsCloud.fn("shop-pc-dns", {}), { ok: true });
  assert.deepEqual([reauths, fetches], [1, 2], "fn 401 NO_PERMISSION renewed once and retried");

  // a second 401 on the retry does not loop forever
  let alwaysFetches = 0, alwaysReauths = 0;
  const broken = createCloud({
    url: "http://cloud.test", key: "k", token: () => "still.bad", business: () => 7,
    fetch: (async () => { alwaysFetches++; return new Response(JSON.stringify({ message: "Invalid JWT" }), { status: 401 }); }) as typeof fetch,
    onAuthRefused: async () => { alwaysReauths++; return true; },
  });
  assert.equal(await code(broken.rpc("apply_sync_batch", {}, {})), "CLOUD_LOGIN_REFUSED");
  assert.deepEqual([alwaysReauths, alwaysFetches], [1, 2], "retries at most once");

  // if the PC stops while onAuthRefused is in flight, do not issue a retry fetch
  const quit = new AbortController();
  let quitFetches = 0;
  const quitting = createCloud({
    url: "http://cloud.test", key: "k", token: () => "old.token", business: () => 7,
    fetch: (async () => { quitFetches++; return new Response(JSON.stringify({ code: "PGRST301" }), { status: 401 }); }) as typeof fetch,
    onAuthRefused: async () => { quit.abort(); return true; },
  });
  assert.equal(await code(quitting.rpc("apply_sync_batch", {}, { quit: quit.signal })), "CLOUD_LOGIN_REFUSED");
  assert.equal(quitFetches, 1, "skipped retry when aborted during renewal");
});

test("createCloudReauth deduplicates concurrent 401s, enforces cooldown, and notifies lifecycle when replaced/closed", async () => {
  let clock = 100_000, renewCalls = 0, forced: boolean[] = [], stopped = false, stateChanges = 0;
  let release = () => {};
  const reauth = createCloudReauth({
    renew: async (force) => {
      renewCalls++;
      forced.push(force);
      await new Promise<void>((r) => { release = r; });
      return true;
    },
    hasToken: () => !stopped,
    isStopped: () => stopped,
    onStateChange: () => { stateChanges++; },
    cooldownMs: 30_000,
    now: () => clock,
  });

  // three concurrent 401s share one forced renew(true)
  const p1 = reauth(), p2 = reauth(), p3 = reauth();
  release();
  assert.deepEqual(await Promise.all([p1, p2, p3]), [true, true, true]);
  assert.deepEqual([renewCalls, forced], [1, [true]]);

  // inside the 30s cooldown: skipped without hitting the cloud again
  clock += 10_000;
  assert.equal(await reauth(), false);
  assert.equal(renewCalls, 1);

  // after the 30s cooldown: allowed again; if renewal discovers PC was replaced/closed, notifies lifecycle right away
  clock += 25_000;
  stopped = true;
  const p4 = reauth();
  release();
  assert.equal(await p4, false);
  assert.deepEqual([renewCalls, stateChanges], [2, 1]);
});
