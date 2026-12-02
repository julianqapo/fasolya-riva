// shop-pc/server/src/live.test.ts — live updates (live.ts) without a database: the protocol the staff app speaks, a change
// reaching only its own business, and every login or subscription the PC does not serve refused.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import WebSocket from "ws";
import { createLive, readChange } from "./live.ts";
import { claimsFor } from "../../../cloud/functions/staff-login/login.ts";
import { signJwt } from "./jwt.ts";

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
