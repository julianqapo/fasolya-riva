// shared/services/supabase/auth.int.test.ts — logging in to the staff app on real rows (NO DUMMY DATA RULE): on the
// development copy of the cloud database a new owner signs up on the restaurant address with an email code and creates
// their business, sets their POS username and password, logs in with it, and closes the business at the end; Riva's
// waiter logs in with theirs. The whole staff app's services are built the way the app builds them
// (supabase/services.ts). The one stand-in is the browser's own storage (localStorage), where the app keeps its login.
// Skipped without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseServices } from "./services.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { errorCode } from "../errors.ts";
import type { Services } from "../db.ts";

// the browser's storage on this device, where the app keeps who is signed in
const kept = new Map<string, string>();
Object.defineProperty(globalThis, "localStorage", { configurable: true, value: {
  getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, String(v)), removeItem: (k: string) => void kept.delete(k) } });

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now(), email = `owner.${stamp}@test.io`, slug = `t${stamp}`, POS = "Boss#2026pos";
const business = { name: "Tigris Grill", slug, timezone: "Asia/Baghdad", currency: { code: "IQD", symbol: "IQD", decimals: 0 } };
let cloud: DevCloud, app: Services;

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  app = supabaseServices(cloud.url, cloud.publishableKey);
});
after(async () => { if (!skip) await cloud.close(); });

test("a new owner: a wrong code is refused; the right one signs in with no business; creating it opens it", { skip }, async () => {
  await app.auth.sendOwnerCode(email);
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
  assert.equal(await code(app.db.settings.closeBusiness()), "REAUTH_NEEDED", "closing needs the owner's email code, never a password");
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
  await lana.auth.sendCode(theirs);
  await lana.auth.verifyCode(theirs, cloud.codeFor(theirs)!);
  await lana.auth.register("Lana Aziz", "Lana");
  await app.auth.sendOwnerCode(theirs);
  assert.equal(await app.auth.verifyOwnerCode(theirs, cloud.codeFor(theirs)!), null, "the staff app asks her for a business");
  await app.auth.signOut();
  await lana.account.deleteAccount();
});

test("closing the business: nobody logs in any more, and its link stays taken", { skip }, async () => {
  await app.auth.sendOwnerCode(email);
  await app.auth.verifyOwnerCode(email, cloud.codeFor(email)!);
  await app.db.settings.closeBusiness();
  assert.equal(await code(app.auth.signInStaff(slug, "boss", POS)), "BUSINESS_CLOSED");
  await app.auth.signOut();
  const other = `other.${stamp}@test.io`;
  await app.auth.sendOwnerCode(other);
  await app.auth.verifyOwnerCode(other, cloud.codeFor(other)!);
  assert.equal(await code(app.auth.registerBusiness({ ...business, slug })), "SLUG_TAKEN");
  await app.auth.signOut();
});
