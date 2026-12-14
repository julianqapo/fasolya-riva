// shared/services/supabase/email-language.int.test.ts — the code emails come in the person's own language (owner,
// 2026-12-13; cloud/email-templates/README.md): each template shows the language kept on the login (user_metadata.language),
// so these tests check what the login holds after each real step: a first code asked from a Kurdish screen, a language
// picked in either app, a sign-in, a username-and-password login that cannot reach the email login, a copy that failed.
// Real rows on the development copy of the cloud (NO DUMMY DATA RULE); Supabase Auth is the stand-in of dev-cloud.int.ts,
// which keeps user_metadata the way Supabase does. Skipped without the development cloud database.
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
const stamp = Date.now(), owner = `hevi.${stamp}@test.io`, slug = `l${stamp}`, POS = "Hevi#2026pos";
let cloud: DevCloud, app: Services;

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  app = supabaseServices(cloud.url, cloud.publishableKey);
});
after(async () => { if (!skip) await cloud.close(); });

const ownerIn = async (language: "en" | "ar" | "syr" | "ku") => {
  await app.auth.sendOwnerCode(owner, language);
  return app.auth.verifyOwnerCode(owner, cloud.codeFor(owner)!);
};

test("a new owner asks from a Kurdish screen: the first code email is Kurdish; asking again in English changes nothing", { skip }, async () => {
  await app.auth.sendOwnerCode(owner, "ku");
  assert.equal(cloud.languageFor(owner), "ku", "the new login keeps the screen's language");
  await app.auth.verifyOwnerCode(owner, cloud.codeFor(owner)!);
  await app.auth.registerBusiness({ name: "Hevi Kebab", slug, timezone: "Asia/Baghdad", currency: { code: "IQD", symbol: "IQD" } });
  await app.auth.signOut();
  await app.auth.sendOwnerCode(owner, "en");
  assert.equal(cloud.languageFor(owner), "ku", "an existing login is not changed by the screen it asks from");
});

test("the owner picks a language: their login follows it; a refused one changes nothing", { skip }, async () => {
  await app.auth.verifyOwnerCode(owner, cloud.codeFor(owner)!);
  await app.auth.saveLanguage("en");
  assert.equal(cloud.languageFor(owner), "en");
  assert.equal(await code(app.auth.saveLanguage("fr" as "en")), "INVALID_VALUE");
  assert.equal(cloud.languageFor(owner), "en", "a refused language reaches neither the row nor the login");
});

test("picked under the POS password, the login catches up at the owner's next email sign-in", { skip }, async () => {
  await app.db.settings.setPosLogin("hevi", POS);
  await app.auth.signInStaff(slug, "hevi", POS);
  await app.auth.saveLanguage("syr");
  assert.equal(cloud.languageFor(owner), "en", "a username-and-password login cannot reach the email login (the gap the owner accepted)");
  await app.auth.signOut();
  await ownerIn("en");
  assert.equal(cloud.languageFor(owner), "syr", "signing in with the email copies the saved language");
});

test("a copy that fails leaves the choice saved, and the next sign-in copies it", { skip }, async () => {
  const realFetch = globalThis.fetch;
  globalThis.fetch = (u, o) => (String(u).endsWith("/auth/v1/user") && o?.method === "PUT" ? Promise.reject(new TypeError("fetch failed")) : realFetch(u, o));
  try { await app.auth.saveLanguage("ar"); }
  finally { globalThis.fetch = realFetch; }
  assert.equal(cloud.languageFor(owner), "syr", "the copy failed, and the save did not");
  assert.equal((await app.auth.current())?.language, "ar", "saved on the staff row");
  assert.equal(cloud.languageFor(owner), "ar", "current() is a sign-in check too: it copied it already");
  await app.db.settings.closeBusiness();
  await app.auth.signOut();
});

test("a customer: the first code in the screen's language; then the one they pick; a sign-in on another phone keeps it", { skip }, async () => {
  const lana = supabaseCustomerServices(cloud.url, cloud.publishableKey), email = `lana.lang.${stamp}@test.io`;
  await lana.auth.sendCode(email, "en");
  assert.equal(cloud.languageFor(email), "en");
  await lana.auth.verifyCode(email, cloud.codeFor(email)!);
  await lana.auth.register("Lana Aziz", "Lana");
  await lana.profile.setLanguage("ku");
  assert.equal(cloud.languageFor(email), "ku");
  assert.equal(await code(lana.profile.setLanguage("fr" as "ku")), "INVALID_VALUE");
  assert.equal(cloud.languageFor(email), "ku", "a refused language changes nothing");
  const phone = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  await phone.auth.sendCode(email, "ar");
  await phone.auth.verifyCode(email, cloud.codeFor(email)!);
  assert.equal(cloud.languageFor(email), "ku", "an Arabic screen on another phone does not change her language");
  await lana.account.deleteAccount();
});
