// shop-pc/server/src/network/network.test.ts — which network card tablets reach the PC on (network.ts): one card is used with no
// question; several are asked about, the router's card used meanwhile; the chosen card is remembered (not its address) and
// followed to a new address; a chosen card gone falls back, and the question comes back only when several are left.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { createNetwork, listCards, routeAddress, type Card } from "./network.ts";

const wifi = (ip = "192.168.1.20"): Card => ({ name: "Wi-Fi", address: ip });
const wsl: Card = { name: "vEthernet (WSL)", address: "172.20.48.1" };
const cable: Card = { name: "Ethernet", address: "192.168.1.31" };

test("the cards: a shop-network IPv4 address only, never the PC's own loop or a public one", () => {
  const nic = (address: string, internal = false, family = "IPv4") => ({ address, family, internal }) as never;
  assert.deepEqual(listCards({ lo: [nic("127.0.0.1", true)], "vEthernet (WSL)": [nic("fe80::1", false, "IPv6"), nic("172.20.48.1")],
    "Wi-Fi": [nic("192.168.1.20")], vpn: [nic("100.64.0.7")], wan: [nic("8.8.8.8")] }),
    [{ name: "vEthernet (WSL)", address: "172.20.48.1" }, { name: "Wi-Fi", address: "192.168.1.20" }]);
});

test("one card: used, nothing asked", async () => {
  const n = createNetwork({ file: join(mkdtempSync(join(tmpdir(), "fasolya-net-")), "network.json"), list: () => [wifi()], route: async () => null, log: () => undefined });
  await n.refresh();
  assert.deepEqual({ address: n.address(), ask: n.status().ask }, { address: "192.168.1.20", ask: false });
});

test("several, before the route is known: no address, so a restart cannot point the name at the first card", () => {
  const n = createNetwork({ file: join(mkdtempSync(join(tmpdir(), "fasolya-net-")), "network.json"), list: () => [wsl, wifi()],
    route: async () => "192.168.1.20", log: () => undefined });
  assert.equal(n.address(), null, "before: 172.20.48.1 for up to five minutes");
  assert.equal(n.status().recommended, null);
  assert.equal(n.status().ask, true);
  const main = readFileSync(new URL("../main.ts", import.meta.url), "utf8");
  assert.match(main, /function followRoute\(\)/);
  assert.match(main, /void network\.refresh\(\)\.then\(followRoute\)/);
  assert.match(main, /if \(ok\) followRoute\(\)/);
});

test("several: the router's card is recommended and used until someone chooses, even when a hidden card is listed first", async () => {
  const n = createNetwork({ file: join(mkdtempSync(join(tmpdir(), "fasolya-net-")), "network.json"), list: () => [wsl, wifi()],
    route: async () => "192.168.1.20", log: () => undefined });
  await n.refresh();
  const s = n.status();
  assert.equal(s.ask, true, "the setup page asks");
  assert.equal(s.recommended, "Wi-Fi");
  assert.equal(n.address(), "192.168.1.20", "before: 172.20.48.1, which no tablet reaches");
});

test("chosen: remembered by card, after a restart and when the router gives a new address; a new card asks nothing", async () => {
  const file = join(mkdtempSync(join(tmpdir(), "fasolya-net-")), "network.json");
  let cards = [wifi(), cable];
  const n = createNetwork({ file, list: () => cards, route: async () => "192.168.1.20", log: () => undefined });
  await n.refresh();
  assert.equal(n.choose("Ethernet"), true);
  assert.deepEqual({ address: n.address(), ask: n.status().ask, chosen: n.status().chosen }, { address: "192.168.1.31", ask: false, chosen: "Ethernet" });
  // the PC restarts: the choice is still there
  const again = createNetwork({ file, list: () => cards, route: async () => "192.168.1.20", log: () => undefined });
  assert.equal(again.address(), "192.168.1.31");
  // the router hands the cable a new address: followed, no question
  cards = [wifi(), { ...cable, address: "192.168.1.44" }];
  assert.equal(again.address(), "192.168.1.44");
  // a VPN adds a card: nothing changes
  cards = [wifi(), { ...cable, address: "192.168.1.44" }, { name: "VPN", address: "10.8.0.2" }];
  assert.deepEqual({ address: again.address(), ask: again.status().ask }, { address: "192.168.1.44", ask: false });
});

test("the chosen card gone: one left is used; several left, the question comes back; a card not there cannot be chosen", async () => {
  const file = join(mkdtempSync(join(tmpdir(), "fasolya-net-")), "network.json");
  let cards = [wifi(), cable];
  const n = createNetwork({ file, list: () => cards, route: async () => "192.168.1.20", log: () => undefined });
  await n.refresh();
  n.choose("Ethernet");
  cards = [wifi()];   // the cable is pulled out
  assert.deepEqual({ address: n.address(), ask: n.status().ask }, { address: "192.168.1.20", ask: false });
  cards = [wifi(), wsl];   // still gone, and two cards are left
  assert.deepEqual({ address: n.address(), ask: n.status().ask, chosen: n.status().chosen }, { address: "192.168.1.20", ask: true, chosen: null });
  assert.equal(n.choose("Ethernet"), false, "unplugged meanwhile: refused, nothing saved");
  cards = [wifi(), cable];   // plugged back in: the old choice holds again
  assert.equal(n.address(), "192.168.1.31");
});

test("no card at all: no address; the real route lookup answers without sending anything", async () => {
  const n = createNetwork({ file: join(mkdtempSync(join(tmpdir(), "fasolya-net-")), "network.json"), list: () => [], route: async () => null, log: () => undefined });
  assert.deepEqual(n.status(), { cards: [], chosen: null, recommended: null, address: null, ask: false });
  const ip = await routeAddress();
  assert.ok(ip === null || /^\d+\.\d+\.\d+\.\d+$/.test(ip));
});

test("the setup call: at the PC itself with no login, or the owner from a tablet; a waiter, a stranger, a missing card or a bad body is refused and saves nothing", async () => {
  const { Readable } = await import("node:stream");
  const { createHandler } = await import("../tablets/server.ts");
  const { signJwt } = await import("../tablets/jwt.ts");
  const KEY = "test-local-key-".padEnd(48, "x");
  const file = join(mkdtempSync(join(tmpdir(), "fasolya-net-")), "network.json");
  const n = createNetwork({ file, list: () => [wsl, wifi()], route: async () => "192.168.1.20", log: () => undefined });
  await n.refresh();
  const setup = { status: () => ({ stage: "ready", slug: "riva" }) } as never;
  // the owner is staff 1; anyone else is refused. The real check reads is_admin in the database.
  const db = { asLogin: async (_r: string, _c: object, run: (q: (s: string, p: unknown[]) => Promise<{ rows: { r: boolean }[] }>) => unknown) =>
    run(async (_s, p) => ({ rows: [{ r: p[1] === 1, active: 1 }] })) };
  const handler = createHandler({ db: db as never, catalog: {} as never, key: KEY, appDir: "/nonexistent", setup, network: n,
    identity: () => ({ slug: "riva", type: "restaurant", ready: true }) });
  // a request as it arrives from `from` (the connection's own address: a header cannot fake it)
  const call = (from: string, method: string, path: string, body?: unknown, token?: string) => new Promise<{ status: number; body: Record<string, unknown> }>((resolve) => {
    const req = Object.assign(Readable.from(body === undefined ? [] : [Buffer.from(JSON.stringify(body))]), { method, url: path,
      // the PC itself asks at localhost (the installer's page); a tablet at the shop's name
      headers: { host: ["127.0.0.1", "::1"].includes(from) ? "localhost:3400" : "riva.local.fasolya.com", "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) },
      socket: { remoteAddress: from } });
    let status = 0;
    const res = { writeHead(s: number) { status = s; return res; }, setHeader() { return res; }, end(b: string) { resolve({ status, body: JSON.parse(b) }); } };
    void handler(req as never, res as never);
  });
  const now = Math.floor(Date.now() / 1000);
  const staff = await signJwt({ sub: "s", role: "authenticated", id_business: 1, id_staff: 3, iat: now, exp: now + 3600 }, KEY);
  const owner = await signJwt({ sub: "o", role: "authenticated", id_business: 1, id_staff: 1, iat: now, exp: now + 3600 }, KEY);
  const forged = await signJwt({ sub: "s", role: "authenticated", id_business: 1, id_staff: 1, iat: now, exp: now + 3600 }, "another-key".padEnd(48, "y"));
  const tablet = "::ffff:192.168.1.50";
  const stranger = await call(tablet, "GET", "/setup/v1/status");
  assert.deepEqual({ status: stranger.status, code: stranger.body.code }, { status: 401, code: "LOGIN_AGAIN" },
    "from another device, the status needs a staff login");
  const local = await call("127.0.0.1", "GET", "/setup/v1/status");
  const st = local.body.network as { ask: boolean; recommended: string; cards: Card[] };
  assert.equal(local.status, 200);
  assert.deepEqual({ ask: st.ask, recommended: st.recommended, cards: st.cards.length }, { ask: true, recommended: "Wi-Fi", cards: 2 },
    "on this computer the setup page sees the cards, with no login");
  const signed = (await call(tablet, "GET", "/setup/v1/status", undefined, staff)).body.network as { cards: Card[] };
  assert.equal(signed.cards.length, 2, "a staff login of this PC sees them too");
  const door = createHandler({ db: {} as never, catalog: {} as never, key: KEY, appDir: "/nonexistent", setup, network: n,
    identity: () => ({ slug: "riva", type: "restaurant", ready: true }), door: { open: () => true },
    emergency: () => ({ name: "riva-fasolya.local", address: "192.168.1.20", state: "open" }) });
  const onDoor = await new Promise<{ status: number }>((resolve) => {
    const req = Object.assign(Readable.from([]), { method: "GET", url: "/setup/v1/status",
      headers: { host: "riva-fasolya.local" }, socket: { remoteAddress: tablet } });
    const res = { writeHead(s: number) { resolve({ status: s }); return res; }, setHeader() { return res; }, end() { /* the status is written after writeHead */ } };
    void door(req as never, res as never);
  });
  assert.equal(onDoor.status, 200, "the plain emergency door, while open: the page shows whose PC it is before anyone logs in");
  for (const [from, body, token, status, code, why] of [
    [tablet, { card: "vEthernet (WSL)" }, undefined, 401, "LOGIN_AGAIN", "a tablet with no login: a stranger on the Wi-Fi"],
    [tablet, { card: "vEthernet (WSL)" }, forged, 401, "LOGIN_AGAIN", "a login this PC did not sign"],
    [tablet, { card: "Bluetooth" }, owner, 400, "INVALID_VALUE", "a card the PC does not have"],
    [tablet, { card: "Wi-Fi" }, staff, 403, "OWNER_ONLY", "a waiter points the name at a card"],
    ["127.0.0.1", { card: 7 }, undefined, 400, "INVALID_VALUE", "not a name"],
    ["127.0.0.1", { card: "x".repeat(201) }, undefined, 400, "INVALID_VALUE", "too long"],
    ["::1", "Wi-Fi", undefined, 400, "INVALID_VALUE", "not an object"],
  ] as const) {
    const r = await call(from, "POST", "/setup/v1/network", body, token);
    assert.deepEqual({ status: r.status, code: r.body.code }, { status, code }, why);
    assert.equal(n.status().chosen, null, `${why}: nothing saved`);
  }
  // at the PC itself (the installer's localhost page): no login needed
  const here = await call("127.0.0.1", "POST", "/setup/v1/network", { card: "vEthernet (WSL)" });
  assert.equal(here.status, 200);
  assert.deepEqual({ chosen: (here.body.network as { chosen: string }).chosen, address: n.address() }, { chosen: "vEthernet (WSL)", address: "172.20.48.1" });
  // a tablet with the owner's login of this PC
  const tab = await call(tablet, "POST", "/setup/v1/network", { card: "Wi-Fi" }, owner);
  assert.deepEqual({ status: tab.status, chosen: (tab.body.network as { chosen: string; ask: boolean }).chosen, ask: (tab.body.network as { ask: boolean }).ask },
    { status: 200, chosen: "Wi-Fi", ask: false });
  assert.equal(n.address(), "192.168.1.20");
  const waiter = await call(tablet, "POST", "/setup/v1/network", { card: "vEthernet (WSL)" }, staff);
  assert.deepEqual({ status: waiter.status, code: waiter.body.code, address: n.address() },
    { status: 403, code: "OWNER_ONLY", address: "192.168.1.20" }, "a waiter changes nothing once a card is chosen");
});
