// shared/services/supabase/shop-pc.int.test.ts — the owner's Shop PC card on real rows (NO DUMMY DATA RULE): on the
// development copy of the cloud database a new owner signs up, a staff member asks from a new computer to make it the
// business's server (request_local_server, the call the PC's setup page makes with that staff login), and the owner sees
// it, rejects it, approves the next one, and asks to switch to it (SERVER APPROVAL RULE, OWNER REAUTH RULE). The business is
// closed at the end. The shop PC's own setup page (/setup/v1/) is the PC program's, tested in shop-pc/server/src. Skipped
// without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import type { SupabaseClient } from "@supabase/supabase-js";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseServices } from "./services.ts";
import { supabaseShopPc } from "./shop-pc.ts";
import { errorCode } from "../errors.ts";
import { toDbError } from "./errors.ts";
import type { Services } from "../db.ts";

// the browser's storage on the owner's phone, where the app keeps who is signed in
const kept = new Map<string, string>();
Object.defineProperty(globalThis, "localStorage", { configurable: true, value: {
  getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, String(v)), removeItem: (k: string) => void kept.delete(k) } });

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now(), email = `pc.owner.${stamp}@test.io`, slug = `pc${stamp}`, POS = "Boss#2026pos";
let cloud: DevCloud, phone: Services;
/** A new computer at the business, where a staff member logged in on its setup page and asked. */
const ask = async (pc: SupabaseClient) => {
  const id = randomUUID();
  const { error } = await pc.rpc("request_local_server", { p_id_local_server: id });
  assert.equal(error, null);
  return id;
};

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  phone = supabaseServices(cloud.url, cloud.publishableKey);
  await phone.auth.sendOwnerCode(email);
  await phone.auth.verifyOwnerCode(email, cloud.codeFor(email)!);
  await phone.auth.registerBusiness({ name: "Shop PC Grill", slug, timezone: "Asia/Baghdad", currency: { code: "IQD", symbol: "IQD", decimals: 0 } });
});
after(async () => {
  if (skip) return;
  try { await phone.db.settings.closeBusiness(); } finally { await cloud.close(); }
});

test("a new business is on the cloud with no shop PC; switching needs the owner's POS login first", { skip }, async () => {
  const s = await phone.db.shopPc.status();
  assert.deepEqual([s.syncType, s.hasServer, s.pending, s.ownerPosLogin, s.switchRequestedTo], ["cloud", false, null, false, null]);
  assert.equal(await code(phone.db.shopPc.switchToShopPc()), "INVALID_VALUE", "nobody could log in on the shop PC");
  assert.equal(await code(phone.db.shopPc.moveToCloud()), "INVALID_VALUE", "already on the cloud");
});

test("a PC asks; the owner rejects it, approves exactly the next one shown, never with a POS login; Riva's waiter sees nothing", { skip }, async () => {
  await phone.db.settings.setPosLogin("boss", POS);
  const pos = await cloud.login(slug, "boss", POS);
  const first = await ask(pos);
  const card = (await phone.db.shopPc.status()).pending!;
  assert.deepEqual([card.id, card.requestedBy], [first, null], "the owner asked (their POS login): no other name to show");
  await phone.db.shopPc.reject();
  assert.equal((await phone.db.shopPc.status()).pending, null);
  assert.equal(await code(phone.db.shopPc.approve(first)), "SERVER_NOT_PENDING", "the rejected one");

  const second = await ask(pos), third = await ask(pos);
  assert.equal((await phone.db.shopPc.status()).pending?.id, third, "a new request replaces the waiting one");
  assert.equal(await code(phone.db.shopPc.approve(second)), "SERVER_NOT_PENDING", "the owner approves only the PC shown");
  assert.equal(await code(supabaseShopPc(pos, cloud.url, () => {}).approve(third)), "REAUTH_NEEDED", "a password login, reachable from the internet");
  assert.equal(await code(supabaseShopPc(await cloud.waiter(), cloud.url, () => {}).status()), "NO_PERMISSION");
  await phone.db.shopPc.approve(third);
  const s = await phone.db.shopPc.status();
  assert.deepEqual([s.hasServer, s.pending, s.ownerPosLogin, !!s.approvedAt], [true, null, true, true]);
  const { error } = await pos.rpc("request_local_server", { p_id_local_server: third });
  assert.equal(error && toDbError(error).code, "INVALID_VALUE", "it is already the server");
});

test("with an approved PC and a POS login, the owner asks to switch to it; asking to move back while on the cloud is refused", { skip }, async () => {
  assert.equal(await code(supabaseShopPc(await cloud.login(slug, "boss", POS), cloud.url, () => {}).switchToShopPc()), "REAUTH_NEEDED");
  await phone.db.shopPc.switchToShopPc();
  const s = await phone.db.shopPc.status();
  assert.deepEqual([s.syncType, s.switchRequestedTo], ["cloud", "hybrid"], "nothing moves until the PC starts the switch");
  assert.equal(await code(phone.db.shopPc.moveToCloud()), "INVALID_VALUE");
});
