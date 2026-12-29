// shared/services/supabase/live.test.ts — live updates (live.ts): a staff tablet joins with its login from the first message.
// Found on the real cloud (2026-12-02): a screen opened right after the login joined without it, and the cloud kept the tablet
// as a stranger, sending it an empty "something changed" for every business's orders. And a customer's chat is read again once a lost
// connection is back (the staff's: shop-pc/server/src/tablets/live.test.ts). The server here records what the
// app's own services send and at most accepts a join; it sends no change, so no business data is made up.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { createClient } from "@supabase/supabase-js";
import { WebSocketServer } from "ws";
import { supabaseBills } from "./bills.ts";
import { onReturn, watchTables } from "./live.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { supabaseOnlineOrders } from "./online-orders.ts";

const part = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
const TOKEN = `${part({ alg: "HS256", typ: "JWT" })}.${part({ exp: 4_000_000_000 })}.c2ln`;
const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

// first in the file: while its clock is the test's own, another test's timers could not be cleared
test("the customer's chat: the phone lost its connection and is back, so the chat is read again, once", async (t) => {
  // the client's own timers (reconnect, heartbeat, closing 50 seconds after its last channel) are moved by the test; `wait` is real
  const real = setTimeout, wait = (ms: number) => new Promise((r) => real(r, ms));
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const server = createServer(), wss = new WebSocketServer({ server });
  let joins = 0;
  wss.on("connection", (ws) => ws.on("message", (d) => {   // accepts each join as the cloud does, and sends no change at all
    const [joinRef, ref, topic, event, payload] = JSON.parse(String(d)) as [string, string, string, string, { config?: { postgres_changes?: object[] } }];
    if (event === "phx_join") joins++;
    ws.send(JSON.stringify([joinRef, ref, topic, "phx_reply", { status: "ok", response: { postgres_changes: (payload.config?.postgres_changes ?? []).map((c, i) => ({ ...c, id: i + 1 })) } }]));
  }));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const until = async (ok: () => boolean) => { for (let i = 0; i < 200 && !ok(); i++) { await wait(10); t.mock.timers.tick(100); } };
  let reads = 0;
  const { table } = supabaseCustomerServices(`http://127.0.0.1:${(server.address() as AddressInfo).port}`, "key");
  const stop = table.watch(1, () => { reads++; });
  try {
    await until(() => joins === 1);
    await wait(100);
    assert.equal(reads, 0, "the first join reads nothing twice");
    for (const c of wss.clients) c.terminate();
    await until(() => reads > 0);
    await wait(100);
    assert.deepEqual([joins, reads], [2, 1], "back: read again, though no new message came");
  } finally {
    stop();
    await wait(50);
    t.mock.timers.tick(60_000);
    await wait(50);
    t.mock.timers.reset();
    for (const c of wss.clients) c.terminate();
    wss.close(); server.close();
  }
});

for (const [name, service] of [["bills", supabaseBills], ["online orders", supabaseOnlineOrders]] as const) {
  test(`${name}: a tablet whose person logged in after the page opened joins with their login`, async () => {
    const server = createServer(), wss = new WebSocketServer({ server });
    const joins: (string | undefined)[] = [];
    wss.on("connection", (ws) => ws.on("message", (d) => {
      const [, , , event, payload] = JSON.parse(String(d)) as [string, string, string, string, { access_token?: string }];
      if (event === "phx_join") joins.push(payload.access_token);
    }));
    await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
    let login: string | null = null;   // the login page: nobody is logged in yet
    const client = createClient(`http://127.0.0.1:${(server.address() as AddressInfo).port}`, "key", { accessToken: async () => login });
    await pause(50);
    login = TOKEN;                     // the person logs in, and the first screen opens
    try {
      const db = service(client, () => {});
      const stop = db.watch(() => {});
      for (let i = 0; i < 100 && !joins.length; i++) await pause(20);
      stop();
      db.watch(() => {})();            // a screen left before it joined never joins
      await pause(100);
      assert.deepEqual(joins, [TOKEN]);
    } finally {
      client.realtime.disconnect();
      for (const c of wss.clients) c.terminate();
      wss.close(); server.close();
    }
  });
}

test("onReturn resyncs when the first join fails or closes before ever subscribing", () => {
  let reads = 0, closed = 0;
  const status = onReturn(() => { reads++; }, () => { closed++; });
  status("CHANNEL_ERROR");
  status("SUBSCRIBED");
  assert.equal(reads, 1, "first SUBSCRIBED after an initial error resyncs missed changes");
  status("CLOSED");
  assert.equal(closed, 1);
  status("SUBSCRIBED");
  assert.equal(reads, 2, "SUBSCRIBED after CLOSED resyncs");
});

test("the server closes a tablet's channel itself: the tablet joins again without leaking channels and reads what it missed, until the screen is left", async () => {
  const server = createServer(), wss = new WebSocketServer({ server });
  let joins = 0, reads = 0;
  wss.on("connection", (ws) => ws.on("message", (d) => {
    const [joinRef, ref, topic, event, payload] = JSON.parse(String(d)) as [string, string, string, string, { config?: { postgres_changes?: object[] } }];
    if (event !== "phx_join") return;
    ws.send(JSON.stringify([joinRef, ref, topic, "phx_reply", { status: "ok", response: { postgres_changes: (payload.config?.postgres_changes ?? []).map((c, i) => ({ ...c, id: i + 1 })) } }]));
    if (++joins < 3) ws.send(JSON.stringify([joinRef, null, topic, "phx_close", {}]));
  }));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const client = createClient(`http://127.0.0.1:${(server.address() as AddressInfo).port}`, "key", { accessToken: async () => TOKEN });
  try {
    const stop = watchTables(client, "bills", ["reservation"], () => { reads++; }, 20);
    for (let i = 0; i < 100 && reads < 2; i++) await pause(20);
    assert.deepEqual([joins, reads], [3, 2], "before: joined once, and the screen stood still until it was opened again");
    assert.equal(client.getChannels().length, 1, "previous closed channels are removed on rejoin, never leaked");
    // Wait > 5 * rejoinMs while the 3rd channel stays healthy: removing the closed channel must not trigger a rejoin loop.
    await pause(120);
    assert.deepEqual([joins, reads], [3, 2], "healthy rejoined channel stays quiet without looping");
    assert.equal(client.getChannels().length, 1);
    stop();
    await pause(100);
    assert.equal(joins, 3, "left: never again");
    assert.equal(client.getChannels().length, 0, "stop removes the active channel");
  } finally {
    client.realtime.disconnect();
    for (const c of wss.clients) c.terminate();
    wss.close(); server.close();
  }
});

// guard: every live screen goes through live.ts (both staff and customer), so setAuth, rejoin and resync never drift
test("no service opens a live connection of its own", () => {
  const dir = new URL(".", import.meta.url);
  const own = readdirSync(dir).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts") && /\.channel\(/.test(readFileSync(new URL(f, dir), "utf8")));
  assert.deepEqual(own.sort(), ["live.ts"]);
  // and each reads again after a lost connection came back
  for (const f of own) {
    const src = readFileSync(new URL(f, dir), "utf8");
    assert.equal([...src.matchAll(/\.subscribe\(/g)].length, [...src.matchAll(/\.subscribe\(onReturn\(|const status = onReturn\(/g)].length, `${f}: .subscribe(onReturn(…))`);
  }
});
