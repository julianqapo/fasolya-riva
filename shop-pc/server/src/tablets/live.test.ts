// shop-pc/server/src/tablets/live.test.ts — live updates (live.ts) without a database: the protocol the staff app speaks, a change
// reaching only its own business, and every login or subscription the PC does not serve refused; what a
// stranger on the Wi-Fi may hold open (no login, silent, too many from one device); the app's own client reads again once reconnected.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import WebSocket from "ws";
import { createLive, readChange } from "./live.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";
import { signJwt, verifyJwt } from "./jwt.ts";
import { createClient } from "@supabase/supabase-js";
import { supabaseBills } from "../../../../shared/services/supabase/bills.ts";

const KEY = "live-test-key-".padEnd(48, "z");
let server: Server, live: ReturnType<typeof createLive>, url = "";
const NOW = () => Math.floor(Date.now() / 1000);

before(async () => {
  live = createLive({ key: KEY });
  server = createServer((_, res) => res.writeHead(404).end());
  server.on("upgrade", (req, socket, head) => live.upgrade(req, socket, head));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  url = `ws://127.0.0.1:${(server.address() as { port: number }).port}/realtime/v1/websocket?vsn=2.0.0`;
});
after(() => { live.close(); server.close(); });

/** A tablet: its frames in order, and a way to wait for the next one. */
async function tablet(at = url) {
  const ws = new WebSocket(at);
  const frames: unknown[][] = [];
  const waiters: ((f: unknown[]) => void)[] = [];
  ws.on("message", (d) => { const f = JSON.parse(d.toString()); const w = waiters.shift(); if (w) w(f); else frames.push(f); });
  await new Promise((r) => ws.on("open", r));
  const next = (ms = 500) => new Promise<unknown[] | null>((resolve) => {
    if (frames.length) { resolve(frames.shift()!); return; }
    const t = setTimeout(() => { waiters.splice(waiters.indexOf(fn), 1); resolve(null); }, ms);
    const fn = (f: unknown[]) => { clearTimeout(t); resolve(f); };
    waiters.push(fn);
  });
  return { ws, next, send: (f: unknown[]) => ws.send(JSON.stringify(f)) };
}
const token = (business: number, iat = NOW()) => signJwt(claimsFor(business, 1000, iat, "s"), KEY);
const bills = [{ event: "*", schema: "public", table: "reservation" }, { event: "*", schema: "public", table: "reservation_order" }];

test("a tablet joins like the app does and gets a change of its own business only", async () => {
  const riva = await tablet(), adam = await tablet();
  riva.send(["1", "1", "realtime:bills-a", "phx_join", { config: { postgres_changes: bills }, access_token: await token(1) }]);
  const joined = await riva.next() as [string, string, string, string, { status: string; response: { postgres_changes: { id: number; table: string }[] } }];
  assert.equal(joined[3], "phx_reply");
  assert.equal(joined[4].status, "ok");
  assert.deepEqual(joined[4].response.postgres_changes.map((b) => b.table), ["reservation", "reservation_order"]);
  adam.send(["1", "1", "realtime:bills-b", "phx_join", { config: { postgres_changes: bills }, access_token: await token(2) }]);
  await adam.next();

  live.deliver({ id_business: 1, table: "reservation_order", op: "INSERT" });
  const change = await riva.next() as [null, null, string, string, { ids: number[]; data: Record<string, unknown> }];
  assert.equal(change[3], "postgres_changes");
  assert.deepEqual(change[4].ids, [joined[4].response.postgres_changes[1].id]);
  assert.equal(change[4].data.table, "reservation_order");
  assert.equal(change[4].data.type, "INSERT");
  assert.deepEqual(change[4].data.record, {}, "no row is ever sent");
  assert.equal(await adam.next(300), null, "Adam's tablet hears nothing of Riva's change");
  live.deliver({ id_business: 1, table: "staff", op: "UPDATE" });
  assert.equal(await riva.next(300), null, "a table this screen does not show sends nothing");
  riva.ws.close(); adam.ws.close();
});

test("heartbeat, leave, and a renewed login of another person closing the channel", async () => {
  const t = await tablet();
  t.send([null, "9", "phoenix", "heartbeat", {}]);
  assert.deepEqual(await t.next(), [null, "9", "phoenix", "phx_reply", { status: "ok", response: {} }]);
  t.send(["1", "1", "realtime:x", "phx_join", { config: { postgres_changes: bills }, access_token: await token(1) }]);
  await t.next();
  t.send(["1", "2", "realtime:x", "access_token", { access_token: await signJwt(claimsFor(1, 2000, NOW(), "s"), KEY) }]);
  assert.equal((await t.next() as unknown[])[3], "phx_close", "another staff member's login does not take over the channel");
  live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" });
  assert.equal(await t.next(300), null);
  t.ws.close();
});

test("refused: no login, a forged or expired one, a row filter, another schema, a bad event", async () => {
  const t = await tablet();
  const refused = async (payload: object, reason: string) => {
    t.send(["1", "1", "realtime:r", "phx_join", payload]);
    const f = await t.next() as [unknown, unknown, unknown, unknown, { status: string; response: { reason: string } }];
    assert.equal(f[4].status, "error");
    assert.equal(f[4].response.reason, reason);
  };
  await refused({ config: { postgres_changes: bills }, access_token: await signJwt(claimsFor(1, 1000, NOW(), "s"), "x".repeat(48)) }, "LOGIN_AGAIN");
  await refused({ config: { postgres_changes: bills }, access_token: await token(1, NOW() - 13 * 3600) }, "LOGIN_AGAIN");
  const ok = await token(1);
  await refused({ config: { postgres_changes: [{ event: "*", schema: "public", table: "reservation", filter: "id=eq.1" }] }, access_token: ok }, "UNSUPPORTED_SUBSCRIPTION");
  await refused({ config: { postgres_changes: [{ event: "*", schema: "auth", table: "users" }] }, access_token: ok }, "UNSUPPORTED_SUBSCRIPTION");
  await refused({ config: { postgres_changes: [{ event: "TRUNCATE", schema: "public", table: "x" }] }, access_token: ok }, "UNSUPPORTED_SUBSCRIPTION");
  await refused({ config: { postgres_changes: [{ event: "*", schema: "public", table: "x; drop" }] }, access_token: ok }, "UNSUPPORTED_SUBSCRIPTION");
  t.send(["garbage"]); t.ws.send("not json");
  t.send([null, "9", "phoenix", "heartbeat", {}]);
  assert.equal((await t.next() as unknown[])[3], "phx_reply", "nonsense is ignored, the connection stays");
  t.ws.close();
});

test("the Supabase client's own order: join with no login, then the login; nothing is heard before it", async () => {
  const t = await tablet();
  t.send(["1", "1", "realtime:late", "phx_join", { config: { postgres_changes: bills } }]);
  assert.equal(((await t.next()) as [unknown, unknown, unknown, unknown, { status: string }])[4].status, "ok");
  live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" });
  assert.equal(await t.next(300), null, "not logged in yet: nothing");
  t.send(["1", "2", "realtime:late", "access_token", { access_token: "forged.token.here" }]);
  assert.equal((await t.next() as unknown[])[3], "phx_close", "a login that is not this PC's closes the channel");
  t.send(["3", "3", "realtime:late2", "phx_join", { config: { postgres_changes: bills } }]);
  await t.next();
  t.send(["3", "4", "realtime:late2", "access_token", { access_token: await token(1) }]);
  t.send([null, "5", "phoenix", "heartbeat", {}]);   // its reply means the login above was read
  await t.next();
  live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" });
  assert.equal((await t.next() as unknown[])[3], "postgres_changes", "logged in: it hears its business");
  t.ws.close();
});

test("only the realtime address becomes a WebSocket", async () => {
  const other = new WebSocket(url.replace("/realtime/v1/websocket", "/rest/v1/place"));
  await new Promise<void>((resolve) => { other.on("error", () => resolve()); other.on("close", () => resolve()); });
  assert.notEqual(other.readyState, other.OPEN);
});

test("the database's wake-up is read strictly", () => {
  assert.deepEqual(readChange('{"id_business": 1, "table": "reservation", "op": "UPDATE"}'), { id_business: 1, table: "reservation", op: "UPDATE" });
  for (const bad of ["1", "{}", '{"id_business": "1", "table": "reservation", "op": "UPDATE"}', '{"id_business": 1, "table": "x y", "op": "UPDATE"}',
    '{"id_business": 1, "table": "reservation", "op": "TRUNCATE"}', "not json"]) assert.equal(readChange(bad), null, bad);
});

test("the emergency door: its logins only through the door, and only while it is open; the door takes no other", async () => {
  let open = true;
  const door = createServer((_, res) => res.writeHead(404).end());
  door.on("upgrade", (req, socket, head) => live.upgrade(req, socket, head, { open: () => open }));
  await new Promise<void>((r) => door.listen(0, "127.0.0.1", r));
  const doorUrl = `ws://127.0.0.1:${(door.address() as { port: number }).port}/realtime/v1/websocket?vsn=2.0.0`;
  const emergencyToken = await signJwt({ ...claimsFor(1, 1000, NOW(), "e"), door: "emergency" }, KEY);
  const join = async (t: Awaited<ReturnType<typeof tablet>>, tok: string) => {
    t.send(["1", "1", "realtime:bills", "phx_join", { config: { postgres_changes: bills }, access_token: tok }]);
    return ((await t.next()) as [unknown, unknown, string, string, { status: string }])[4].status;
  };
  const onNormal = await tablet();
  assert.equal(await join(onNormal, emergencyToken), "error", "an emergency login is refused on the normal address");
  const atDoor = await tablet(doorUrl), normalAtDoor = await tablet(doorUrl);
  assert.equal(await join(normalAtDoor, await token(1)), "error", "the door takes no normal login");
  assert.equal(await join(atDoor, emergencyToken), "ok", "the door's own login, while it is open");
  live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" });
  assert.equal(((await atDoor.next()) as unknown[])[3], "postgres_changes");
  open = false;   // the internet is back: the door shuts
  live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" });
  assert.equal(((await atDoor.next()) as unknown[])[3], "phx_close", "its channel closes: it hears nothing more");
  for (const t of [onNormal, atDoor, normalAtDoor]) t.ws.close();
  door.close();
});

/** A shop PC of its own for the limits; the device's address comes from the test (?from=), since all its tablets are this computer. */
async function shopPc() {
  const here = createLive({ key: KEY });
  const s = createServer((_, res) => res.writeHead(404).end());
  const sockets = new Set<import("node:stream").Duplex>();
  s.on("upgrade", (req, socket, head) => {
    sockets.add(socket);
    Object.defineProperty(req.socket, "remoteAddress", { value: new URL(req.url!, "http://pc").searchParams.get("from") ?? "192.168.1.50", configurable: true });
    here.upgrade(req, socket, head);
  });
  await new Promise<void>((r) => s.listen(0, "127.0.0.1", r));
  const base = `127.0.0.1:${(s.address() as { port: number }).port}`;
  return { at: (from: string) => `ws://${base}/realtime/v1/websocket?vsn=2.0.0&from=${from}`, http: `http://${base}`, live: here,
    drop: () => { for (const x of sockets) x.destroy(); },
    end: () => { here.close(); s.closeAllConnections(); s.close(); } };
}
const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

test("a connection nobody logs in on is closed after 30 seconds, whatever it sends; a silent one after 90; a tablet at work stays all evening", async (t) => {
  t.mock.timers.enable({ apis: ["setInterval"] });
  const pc = await shopPc();
  const [stranger, joiner, forger, worker, asleep] = await Promise.all(["1", "2", "3", "4", "5"].map((n) => tablet(pc.at(`192.168.1.${n}`))));
  const beat = (x: typeof worker) => { if (x!.ws.readyState === WebSocket.OPEN) x!.send([null, "9", "phoenix", "heartbeat", {}]); };
  const join = async (x: typeof worker, login?: string) => { x!.send(["1", "1", "realtime:x", "phx_join", { config: { postgres_changes: bills }, ...(login ? { access_token: login } : {}) }]); await x!.next(); };
  await join(joiner);                                  // joined, and never sends a login
  await join(forger, (await token(1)).slice(0, -3) + "abc");
  await join(worker, await token(1));
  await join(asleep, await token(1));
  const pass = async () => { for (const x of [stranger, joiner, forger, worker]) beat(x); await pause(15); t.mock.timers.tick(10_000); await pause(15); };
  const open = () => [stranger, joiner, forger, worker, asleep].map((x) => x!.ws.readyState === WebSocket.OPEN);
  await pass(); await pass();
  assert.deepEqual(open(), [true, true, true, true, true], "20 seconds: time to log in");
  await pass();
  assert.deepEqual(open(), [false, false, false, true, true], "30 seconds without a login: closed, also while it says it is there");
  for (let i = 0; i < 5; i++) await pass();
  assert.deepEqual(open().slice(3), [true, true], "80 seconds: a hidden browser page speaks only once a minute");
  await pass();
  assert.deepEqual(open().slice(3), [true, false], "90 seconds silent: the tablet is gone");
  for (let i = 0; i < 30; i++) await pass();
  assert.equal(open()[3], true, "the tablet at work is never cut off");
  for (let x = await worker!.next(50); x; x = await worker!.next(50)) { /* its heartbeats' answers */ }
  pc.live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" });
  assert.equal(((await worker!.next()) as unknown[])[3], "postgres_changes", "and it still hears its shop");
  t.mock.timers.reset();
  worker!.ws.terminate();
  pc.end();
});

test("at most 50 connections from one device; the other tablets still come in, and a closed one gives its place back", async () => {
  const pc = await shopPc();
  const attempt = (from: string) => new Promise<WebSocket | null>((r) => { const ws = new WebSocket(pc.at(from)); ws.on("open", () => r(ws)); ws.on("error", () => r(null)); });
  const stranger = [];
  for (let i = 0; i < 50; i++) stranger.push(await attempt("192.168.1.99"));
  assert.ok(stranger.every(Boolean), "fifty");
  assert.equal(await attempt("192.168.1.99"), null, "not one more");
  const waiter = await attempt("192.168.1.20");
  assert.ok(waiter, "the waiter's tablet comes in");
  stranger[0]!.terminate();
  await pause(50);
  assert.ok(await attempt("192.168.1.99"), "one closed, one may open");
  pc.end();
});

test("the staff app's own client: cut off, it comes back by itself and the screen reads again, once", async () => {
  const pc = await shopPc();
  const login = await token(1);
  const client = createClient(pc.http, "shop-pc", { accessToken: async () => login });
  let reads = 0;
  const stop = supabaseBills(client, () => {}).watch(() => { reads++; });
  const until = async (ok: () => boolean) => { for (let i = 0; i < 200 && !ok(); i++) await pause(25); };
  const heard = async () => { const n = reads; await until(() => { pc.live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" }); return reads > n; }); };
  await pause(300);
  assert.equal(reads, 0, "joining the first time reads nothing twice");
  await heard();
  assert.ok(reads > 0, "it hears its shop");
  await pause(100);
  const before = reads;
  pc.drop();                                    // the Wi-Fi was gone, or the PC closed a tablet that slept
  await until(() => reads > before);
  await pause(200);
  assert.equal(reads, before + 1, "back: the screen reads what it missed, with no new change needed");
  stop(); client.realtime.disconnect();
  pc.end();
});

test("hybrid mode accepts only this PC's own logins on WebSockets; cloud logins work in cloud mode only", async (t) => {
  const CLOUD_KEY = "cloud-key-only-".padEnd(48, "c");
  let mode: "local" | "cloud" = "local";
  const here = createLive({ key: KEY, mode: () => mode, verify: (tok, n) => verifyJwt(tok, CLOUD_KEY, n) });
  const s = createServer((_, res) => res.writeHead(404).end());
  s.on("upgrade", (req, socket, head) => here.upgrade(req, socket, head));
  await new Promise<void>((r) => s.listen(0, "127.0.0.1", r));
  t.after(() => { here.close(); s.closeAllConnections(); s.close(); });
  const wsUrl = `ws://127.0.0.1:${(s.address() as { port: number }).port}/realtime/v1/websocket?vsn=2.0.0`;
  const cloudTok = await signJwt(claimsFor(1, 1000, NOW(), "c"), CLOUD_KEY);
  const localTok = await token(1);
  const join = async (tok: string) => {
    const c = await tablet(wsUrl);
    c.send(["1", "1", "realtime:m", "phx_join", { config: { postgres_changes: bills }, access_token: tok }]);
    const reply = await c.next() as [unknown, unknown, unknown, unknown, { status: string; response?: { reason?: string } }];
    c.ws.close();
    return reply[4];
  };
  assert.deepEqual(await join(cloudTok), { status: "error", response: { reason: "LOGIN_AGAIN" } }, "cloud token refused in hybrid mode");
  assert.equal((await join(localTok)).status, "ok", "local token accepted in hybrid mode");
  mode = "cloud";
  assert.equal((await join(cloudTok)).status, "ok", "cloud token accepted in cloud mode");
});

test("disconnectAll drops active tablets without permanently closing WebSocketServer so re-pairing still delivers live updates", async (t) => {
  const pc = await shopPc();
  t.after(() => pc.end());
  const first = await tablet(pc.at("192.168.1.11"));
  first.send(["1", "1", "realtime:b", "phx_join", { config: { postgres_changes: bills }, access_token: await token(1) }]);
  await first.next();
  const closed = new Promise<void>((r) => first.ws.once("close", () => r()));
  pc.live.disconnectAll();
  await closed;
  const second = await tablet(pc.at("192.168.1.12"));
  t.after(() => second.ws.terminate());
  second.send(["1", "1", "realtime:b", "phx_join", { config: { postgres_changes: bills }, access_token: await token(1) }]);
  assert.equal(((await second.next()) as [unknown, unknown, unknown, unknown, { status: string }])[4].status, "ok");
  pc.live.deliver({ id_business: 1, table: "reservation", op: "UPDATE" });
  assert.equal(((await second.next()) as unknown[])[3], "postgres_changes", "live updates still flow after disconnectAll");
});
