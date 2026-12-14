// shared/services/supabase/auth.int.test.ts — logging in to the staff app on real rows (NO DUMMY DATA RULE): on the
// development copy of the cloud database a new owner signs up on the restaurant address with an email code and creates
// their business, sets their POS username and password, logs in with it, and closes the business at the end; Riva's
// waiter logs in with theirs. The whole staff app's services are built the way the app builds them
// (supabase/services.ts). The one stand-in is the browser's own storage (localStorage), where the app keeps its login.
// Skipped without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseServices } from "./services.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { errorCode } from "../errors.ts";
import { passedOn, passOn } from "../../../shop-pc/server/src/tablets/proxy.ts";
import type { Services } from "../db.ts";

// the browser's storage on this device, where the app keeps who is signed in
const kept = new Map<string, string>();
Object.defineProperty(globalThis, "localStorage", { configurable: true, value: {
  getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, String(v)), removeItem: (k: string) => void kept.delete(k) } });

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now(), email = `owner.${stamp}@test.io`, slug = `t${stamp}`, POS = "Boss#2026pos";
const business = { name: "Tigris Grill", slug, timezone: "Asia/Baghdad", currency: { code: "IQD", symbol: "IQD" } };
let cloud: DevCloud, app: Services;

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  app = supabaseServices(cloud.url, cloud.publishableKey);
});
after(async () => { if (!skip) await cloud.close(); });

test("a new owner: a wrong code is refused; the right one signs in with no business; creating it opens it", { skip }, async () => {
  await app.auth.sendOwnerCode(email, "ar");
  const right = cloud.codeFor(email)!;
  assert.equal(await code(app.auth.verifyOwnerCode(email, right === "000000" ? "111111" : "000000")), "WRONG_CODE");
  assert.equal(await app.auth.verifyOwnerCode(email, right), null, "signed in, no business yet");
  assert.deepEqual(await app.auth.pendingOwner(), { email });
  assert.equal(await code(app.auth.registerBusiness({ ...business, slug: "riva" })), "SLUG_TAKEN");
  assert.equal(await code(app.auth.registerBusiness({ ...business, slug: "Not A Link" })), "INVALID_VALUE");
  assert.equal(await code(app.auth.registerBusiness({ ...business, slug: "login" })), "INVALID_VALUE", "a page name of the customer app");
  const s = await app.auth.registerBusiness(business);
  assert.deepEqual([s.isOwner, s.username, s.business.name, s.business.slug, s.business.type, s.business.syncType, s.business.timeZone],
    [true, null, "Tigris Grill", slug, "restaurant", "cloud", "Asia/Baghdad"], "a restaurant, from the address it was made on; on the cloud first");
  assert.equal((await app.auth.current())?.idBusiness, s.idBusiness);
  assert.equal(await app.auth.pendingOwner(), null);
  assert.equal(await code(app.auth.registerBusiness({ ...business, slug: `${slug}-2` })), "NO_PERMISSION", "one business per email: its login is now the owner's");
});

test("the owner's POS login: wrong password or link name is the same refusal; the right one is the owner, not their email", { skip }, async () => {
  await app.db.settings.setPosLogin("boss", POS);
  assert.equal(await code(app.auth.signInStaff(slug, "boss", "wrong")), "WRONG_LOGIN");
  assert.equal(await code(app.auth.signInStaff(`${slug}x`, "boss", POS)), "WRONG_LOGIN");
  const s = await app.auth.signInStaff(slug, "boss", POS);
  assert.deepEqual([s.isOwner, s.username, s.business.slug], [true, "boss", slug]);
  assert.equal((await app.auth.current())?.username, "boss", "the device keeps this login");
  assert.equal(await code(app.db.settings.closeBusiness()), "EMAIL_LOGIN_NEEDED", "closing needs the owner's email login, never the POS password");
  await app.auth.signOut();
  assert.equal(await app.auth.current(), null);
});

test("Riva's waiter logs in to Riva only; a customer's email has no business", { skip }, async () => {
  const s = await app.auth.signInStaff("riva", "waiter", "Waiter#2026");
  assert.deepEqual([s.isOwner, s.username, s.business.slug, s.idBusiness], [false, "waiter", "riva", 1]);
  // the waiter's look is saved on their own row and comes back with the login (staff.color_mode)
  const start = s.colorMode;
  await app.auth.saveColorMode("dark");
  assert.equal((await app.auth.current())?.colorMode, "dark");
  await app.auth.saveColorMode(start);
  assert.equal((await app.auth.current())?.colorMode, start);
  // and their language (staff.language, 0198): saved on their row, back with the login
  await app.auth.saveLanguage("ku");
  assert.equal((await app.auth.current())?.language, "ku");
  await app.auth.saveLanguage("ar");
  assert.equal((await app.auth.current())?.language, "ar");
  assert.equal(await code(app.auth.saveLanguage("fr" as "ar")), "INVALID_VALUE", "only the app's four languages");
  await app.auth.signOut();
  const lana = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  const theirs = `lana.auth.${stamp}@test.io`;
  await lana.auth.sendCode(theirs, "ar");
  await lana.auth.verifyCode(theirs, cloud.codeFor(theirs)!);
  await lana.auth.register("Lana Aziz", "Lana");
  await app.auth.sendOwnerCode(theirs, "ar");
  assert.equal(await app.auth.verifyOwnerCode(theirs, cloud.codeFor(theirs)!), null, "the staff app asks her for a business");
  await app.auth.signOut();
  await lana.account.deleteAccount();
});

test("a weak signal or none: a kept login is \"not known\", never \"signed out\"; log out leaves this device, and only this device", { skip }, async () => {
  const signIn = async () => { await app.auth.sendOwnerCode(email, "ar"); return app.auth.verifyOwnerCode(email, cloud.codeFor(email)!); };
  const realFetch = globalThis.fetch, now = Date.now, asked: string[] = [], told: (string | null)[] = [];
  const offline = (only = "") => { globalThis.fetch = (u, o) => (String(u).includes(only) ? Promise.reject(new TypeError("fetch failed")) : realFetch(u, o)); };
  const online = () => { globalThis.fetch = (u, o) => { asked.push(String(u)); return realFetch(u, o); }; };
  await signIn();
  const stop = app.auth.onChange((s) => told.push(s?.business.name ?? null));
  try {
    offline();
    assert.equal(await code(app.auth.current()), "OFFLINE", "the business could not be read");
    // the owner opens it two hours later: the login must be renewed, and cannot be
    Date.now = () => now() + 2 * 3600_000;
    const [read, page] = await Promise.all([code(app.auth.current()), code(app.db.bills.kitchen())]);
    assert.ok(["OFFLINE", "TIMEOUT"].includes(read), `not signed out: not known (${read})`);
    assert.ok(["OFFLINE", "TIMEOUT"].includes(page), `a page says the same, never sent with no login (${page})`);
    // the signal is back for the renewal, but the read after it fails: nobody is signed out
    offline("/rest/v1/business");
    assert.equal(await code(app.auth.current()), "OFFLINE");
    online();
    assert.equal((await app.auth.current())?.business.name, "Tigris Grill", "the internet is back: the owner never logged in again");
    Date.now = now;
    assert.ok(!told.includes(null), "and no page was told the owner had gone");
    // log out with no internet: gone at once, and still gone when the internet is back
    offline();
    await app.auth.signOut();
    assert.equal(told.at(-1), null);
    online();
    assert.equal(await app.auth.current(), null);
    // the same two hours later, when the library first tries to renew the login for 30 seconds
    await signIn();
    Date.now = () => now() + 2 * 3600_000;
    offline();
    await app.auth.signOut();
    online();
    const before = asked.length;
    assert.equal(await app.auth.current(), null, "nothing is left for whoever opens the app next");
    // the renewal still going gets its answer now, too late: the login it brings is thrown away
    while (!asked.slice(before).some((u) => u.includes("grant_type=refresh_token"))) await new Promise((r) => setTimeout(r, 200));
    await new Promise((r) => setTimeout(r, 500));
    assert.equal(await app.auth.current(), null);
    Date.now = now;
    // with the internet: the cloud ends this device's login, never the one on the owner's phone; also when a waiter logs in here
    await signIn();
    await app.auth.signOut();
    await signIn();
    const w = await app.auth.signInStaff("riva", "waiter", "Waiter#2026");
    assert.equal(w.username, "waiter");
    kept.delete("fasolya:staff-login");   // the waiter's shift is over
    assert.equal(await app.auth.current(), null, "one login per device: the owner's is not under it");
    assert.equal(asked.filter((u) => u.includes("/logout?scope=local")).length, 2);
    assert.equal(asked.some((u) => u.includes("/logout?scope=global")), false);
    await app.auth.signOut();
  } finally { globalThis.fetch = realFetch; Date.now = now; stop(); }
});

test("the shop PC woke up in 2020, so the login it gives \"ended\" years ago: the tablet counts its 12 hours itself", { skip }, async () => {
  const realFetch = globalThis.fetch;
  globalThis.fetch = (async (u: string, init?: RequestInit) => {
    const r = await realFetch(u, init);
    return String(u).endsWith("/staff-login") ? Response.json({ ...await r.json() as object, expires_at: Date.parse("2020-01-01T12:00:00Z") / 1000 }) : r;
  }) as typeof fetch;
  try {
    assert.equal((await app.auth.signInStaff("riva", "waiter", "Waiter#2026")).username, "waiter");
    assert.equal((await app.auth.current())?.username, "waiter", "before: gone at once, and nobody could log in");
    const { expiresAt } = JSON.parse(kept.get("fasolya:staff-login")!) as { expiresAt: number };
    assert.ok(Math.abs(expiresAt - Date.now() / 1000 - 12 * 3600) < 10);
  } finally { globalThis.fetch = realFetch; await app.auth.signOut(); }
});

test("cloud mode at the shop: the owner signed in with their email asks the shop PC with that login, and stays signed in", { skip }, async () => {
  const seen: Record<string, string> = {};
  const pc = createServer((req, res) => {
    const path = new URL(req.url!, "http://pc").pathname;
    if (passedOn(path)) { void passOn(req, res, { cloudUrl: cloud.url, cloudKey: cloud.publishableKey, slug }); return; }
    seen[path] = String(req.headers.authorization);
    if (seen[path] === "Bearer " || !req.headers.authorization) { res.writeHead(401).end("{}"); return; }   // as the PC answers a call with no login
    res.writeHead(200, { "content-type": "application/json" }).end(path.startsWith("/setup/") ? '{"stage":"approved"}' : "[]");
  });
  await new Promise<void>((r) => pc.listen(0, "127.0.0.1", r));
  const shop = supabaseServices(`http://127.0.0.1:${(pc.address() as AddressInfo).port}`, "shop-pc");
  try {
    await shop.auth.sendOwnerCode(email, "ar");
    assert.equal((await shop.auth.verifyOwnerCode(email, cloud.codeFor(email)!))?.isOwner, true);
    assert.deepEqual(await shop.db.printers.found(), []);
    assert.deepEqual(await shop.db.onlineOrders.conflicts(), []);
    await shop.db.shopPc.pcVersion();
    await shop.db.shopPc.setupStatus();
    assert.equal(Object.keys(seen).length, 4);
    for (const [path, login] of Object.entries(seen)) assert.match(login, /^Bearer [\w-]+\.[\w-]+\.[\w-]+$/, path);
    assert.equal((await shop.auth.current())?.isOwner, true, "before: the first of these signed the owner out");
  } finally { await shop.auth.signOut(); pc.closeAllConnections(); pc.close(); }
});

test("a login the server refuses, or that may no longer read its business, is signed out, not \"could not be checked\"", { skip }, async () => {
  await app.auth.signInStaff("riva", "waiter", "Waiter#2026");
  const key = [...kept.keys()].find((k) => k === "fasolya:staff-login")!, login = JSON.parse(kept.get(key)!) as { token: string };
  kept.set(key, JSON.stringify({ ...login, token: `${login.token.slice(0, -4)}AAAA` }));   // a key that was replaced
  assert.equal(await code(app.auth.current()), "LOGIN_AGAIN");
  await app.auth.signOut();
});

test("closing the business: nobody logs in any more, and its link stays taken", { skip }, async () => {
  await app.auth.sendOwnerCode(email, "ar");
  await app.auth.verifyOwnerCode(email, cloud.codeFor(email)!);
  await app.db.settings.closeBusiness();
  assert.equal(await code(app.auth.signInStaff(slug, "boss", POS)), "BUSINESS_CLOSED");
  await app.auth.signOut();
  const other = `other.${stamp}@test.io`;
  await app.auth.sendOwnerCode(other, "ar");
  await app.auth.verifyOwnerCode(other, cloud.codeFor(other)!);
  assert.equal(await code(app.auth.registerBusiness({ ...business, slug })), "SLUG_TAKEN");
  await app.auth.signOut();
});
