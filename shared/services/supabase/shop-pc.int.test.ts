// shared/services/supabase/shop-pc.int.test.ts — the owner's Shop PC card on real rows (NO DUMMY DATA RULE): on the
// development copy of the cloud database a new owner signs up, a staff member asks from a new computer to make it the
// business's server (request_local_server, the call the PC's setup page makes with that staff login), and the owner sees
// it, rejects it, approves the next one, and asks to switch to it (SERVER APPROVAL RULE, OWNER REAUTH RULE). The business is
// closed at the end. The shop PC's own setup page (/setup/v1/) is the PC program's, tested in shop-pc/server/src. Skipped
// without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createHash, randomBytes } from "node:crypto";
import type { SupabaseClient } from "@supabase/supabase-js";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseServices } from "./services.ts";
import { supabaseShopPc } from "./shop-pc.ts";
import { errorCode } from "../errors.ts";
import { toDbError } from "./errors.ts";
import type { Services } from "../db.ts";
import { createPairing } from "../../../shop-pc/server/src/start/pairing.ts";

// the browser's storage on the owner's phone, where the app keeps who is signed in
const kept = new Map<string, string>();
Object.defineProperty(globalThis, "localStorage", { configurable: true, value: {
  getItem: (k: string) => kept.get(k) ?? null, setItem: (k: string, v: string) => void kept.set(k, String(v)), removeItem: (k: string) => void kept.delete(k) } });

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const stamp = Date.now(), email = `pc.owner.${stamp}@test.io`, slug = `pc${stamp}`, POS = "Boss#2026pos";
let cloud: DevCloud, phone: Services;
/** A new computer at the business, where a staff member logged in on its setup page and asked. It sends its secret; the cloud
 *  and the owner's screen know only the id made from it (SHOP PC SECRET RULE). */
const newPc = () => randomBytes(32).toString("base64url");
const idOf = (secret: string) => createHash("sha256").update(secret).digest("hex").slice(0, 32).replace(/(.{8})(.{4})(.{4})(.{4})/, "$1-$2-$3-$4-");
const ask = async (pc: SupabaseClient, secret = newPc()) => {
  const { error } = await pc.rpc("request_local_server", { p_secret: secret });
  assert.equal(error, null);
  return idOf(secret);
};

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  phone = supabaseServices(cloud.url, cloud.publishableKey);
  await phone.auth.sendOwnerCode(email, "ar");
  await phone.auth.verifyOwnerCode(email, cloud.codeFor(email)!);
  await phone.auth.registerBusiness({ name: "Shop PC Grill", slug, timezone: "Asia/Baghdad", currency: { code: "IQD", symbol: "IQD" } });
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

  const thirdPc = newPc(), second = await ask(pos), third = await ask(pos, thirdPc);
  assert.equal((await phone.db.shopPc.status()).pending?.id, third, "a new request replaces the waiting one");
  assert.equal(await code(phone.db.shopPc.approve(second)), "SERVER_NOT_PENDING", "the owner approves only the PC shown");
  assert.equal(await code(supabaseShopPc(pos, cloud.url, () => {}).approve(third)), "EMAIL_LOGIN_NEEDED", "a password login, reachable from the internet");
  assert.equal(await code(supabaseShopPc(await cloud.waiter(), cloud.url, () => {}).status()), "NO_PERMISSION");
  await phone.db.shopPc.approve(third);
  const s = await phone.db.shopPc.status();
  assert.deepEqual([s.hasServer, s.pending, s.ownerPosLogin, !!s.approvedAt], [true, null, true, true]);
  const { error } = await pos.rpc("request_local_server", { p_secret: thirdPc });
  assert.equal(error && toDbError(error).code, "INVALID_VALUE", "it is already the server");
});

test("SHOP PC SECRET RULE, the PC's own program against the real cloud functions: approved, known again after a restart; nobody else is it", { skip }, async () => {
  const start = (key: string) => createPairing({ key, cloudUrl: cloud.url, cloudKey: cloud.publishableKey,
    own: { read: async () => ({ built: "20261203091000000001", copy: null }), open: async () => undefined } });
  const pc = await start(newPc() + stamp), key = newPc();
  assert.equal(await pc.renew(), false);
  assert.equal(pc.stage(), "unpaired", "a PC nobody asked for");
  const real = await start(key), id = real.state().id_local_server;
  await real.ask(slug, "boss", POS);
  assert.equal((await phone.db.shopPc.status()).pending?.id, id, "the cloud made the same id from the secret as the PC");
  await phone.db.shopPc.approve(id);
  const again = await start(key);   // restarted: nothing was kept but its key
  assert.equal(await again.renew(), true);
  assert.deepEqual([again.stage(), again.identity()?.slug], ["approved", slug]);
  const thief = await start(newPc());
  await thief.ask(slug, "boss", POS);
  assert.deepEqual([thief.stage(), thief.login("server")], ["waiting", null], "another machine, even with the owner's shop password, only waits");
  await again.renew(true);
  assert.equal(again.stage(), "approved", "the shop's PC works on");
  await phone.db.shopPc.reject();
  const r = await fetch(`${cloud.url}/functions/v1/staff-login`, { method: "POST", body: JSON.stringify({ kind: "server", slug, id_local_server: id }) });
  assert.equal(r.status, 400, "the way in before this rule: the link name and the id");
});

test("with an approved PC and a POS login, the owner asks to switch to it; asking to move back while on the cloud is refused", { skip }, async () => {
  assert.equal(await code(supabaseShopPc(await cloud.login(slug, "boss", POS), cloud.url, () => {}).switchToShopPc()), "EMAIL_LOGIN_NEEDED");
  await phone.db.shopPc.switchToShopPc();
  const s = await phone.db.shopPc.status();
  assert.deepEqual([s.syncType, s.switchRequestedTo], ["cloud", "hybrid"], "nothing moves until the PC starts the switch");
  assert.equal(await code(phone.db.shopPc.moveToCloud()), "INVALID_VALUE");
});

test("GO BACK TO CLOUD: the owner stops a switch that is still going on; not with the shop's password, and not twice", { skip }, async () => {
  assert.equal(await code(supabaseShopPc(await cloud.login(slug, "boss", POS), cloud.url, () => {}).goBackToCloud()), "EMAIL_LOGIN_NEEDED");
  assert.equal(await code(supabaseShopPc(await cloud.waiter(), cloud.url, () => {}).goBackToCloud()), "NO_PERMISSION");
  assert.equal((await phone.db.shopPc.status()).switchRequestedTo, "hybrid", "a refusal stops nothing");
  await phone.db.shopPc.goBackToCloud();
  const s = await phone.db.shopPc.status();
  assert.deepEqual([s.syncType, s.switchRequestedTo, s.hasServer], ["cloud", null, false], "the cloud works again, and that PC is switched off");
  assert.equal(await code(phone.db.shopPc.goBackToCloud()), "SWITCH_FINISHED");
});

test("CANCEL THE MOVE: nothing to cancel on a business that works on the cloud; never by a waiter", { skip }, async () => {
  assert.equal(await code(supabaseShopPc(await cloud.waiter(), cloud.url, () => {}).cancelMove()), "NO_PERMISSION");
  assert.equal(await code(phone.db.shopPc.cancelMove()), "SWITCH_FINISHED", "no move back to the cloud is asked");
  const s = await phone.db.shopPc.status();
  assert.deepEqual([s.syncType, s.switchRequestedTo], ["cloud", null], "a refusal changes nothing");
});
