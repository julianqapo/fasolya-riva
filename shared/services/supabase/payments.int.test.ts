// shared/services/supabase/payments.int.test.ts — the Settings service's online payment account (ONLINE PAYMENT GATEWAY
// RULE) on real rows (NO DUMMY DATA RULE): Riva's owner and waiter on the development cloud database (dev-cloud.int.ts).
// The account is saved the way the payment-gateway cloud function saves it once ZainCash accepted the logins: the real
// save_payment_gateway, as the role fasolya_payments (the cloud function itself, with the Vault and ZainCash's test server, is
// tested in payment-gateway.int.test.ts on Adam's business; here the secret's id is only an id). Then the
// owner reads it and switches it on and off as on the page; a refused check switches it off. Runs again from any state.
// Skipped without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseSettings } from "./settings.ts";
import { errorCode } from "../errors.ts";
import type { SettingsDb } from "../settings.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
/** Riva's ZainCash account as the owner reads it: other tests save her other providers (late-payments.int.test.ts: FastPay). */
const zaincash = async () => (await owner.business()).payments!.find((g) => g.provider === "zaincash")!;
let dev: DevCloud, owner: SettingsDb, waiter: SettingsDb;

/** What the payment-gateway cloud function does after ZainCash answered: one transaction, as fasolya_payments. */
async function asCloudFunction(sql: string, args: unknown[]) {
  await dev.admin.query("BEGIN");
  try {
    await dev.admin.query("SET LOCAL ROLE fasolya_payments");
    await dev.admin.query(sql, args);
    await dev.admin.query("COMMIT");
  } catch (e) { await dev.admin.query("ROLLBACK"); throw e; }
}

before(async () => {
  if (skip) return;
  dev = await startDevCloud();
  const fn = { url: `${dev.url}/functions/v1`, key: dev.publishableKey, token: async () => null };
  owner = supabaseSettings(await dev.owner(1), () => {}, fn);
  waiter = supabaseSettings(await dev.waiter("riva"), () => {}, fn);
});
after(async () => { if (!skip) await dev.close(); });

test("the owner's ZainCash account: read without its secret, switched on only once ZainCash accepted it", { skip }, async () => {
  const before_ = (await owner.business()).payments;
  assert.ok(Array.isArray(before_), "the owner reads the accounts (none, or one left by a run before)");
  if (before_!.some((g) => g.enabled)) await owner.setPaymentGatewayEnabled("zaincash", false);
  assert.equal((await waiter.business()).payments, null, "a waiter sees no payment account");

  const idOwner = (await dev.admin.query("SELECT id FROM public.staff WHERE id_business = 1 AND is_admin")).rows[0].id as number;
  await asCloudFunction("SELECT public.save_payment_gateway(1, $1, 'zaincash', $2::jsonb, true, $3::uuid, $4)",
    [idOwner, JSON.stringify({ client_id: "758055f4a8044779a35f6ceb69f858b3" }), randomUUID(), "Pefp"]);
  const z = await zaincash();
  assert.deepEqual({ ...z, checkedAt: z.checkedAt instanceof Date }, { provider: "zaincash", settings: { client_id: "758055f4a8044779a35f6ceb69f858b3" },
    secretLast4: "Pefp", testMode: true, enabled: false, checkedAt: true, checkPassed: true });

  assert.equal(await code(waiter.setPaymentGatewayEnabled("zaincash", true)), "NO_PERMISSION");
  await owner.setPaymentGatewayEnabled("zaincash", true);
  assert.equal((await zaincash()).enabled, true, "customers may pay with it");

  // ZainCash refuses the logins at a later check: switched off, and it stays off until they work again
  await asCloudFunction("SELECT public.record_payment_gateway_test(1, 'zaincash', false)", []);
  const off = await zaincash();
  assert.deepEqual([off.enabled, off.checkPassed], [false, false]);
  assert.equal(await code(owner.setPaymentGatewayEnabled("zaincash", true)), "GATEWAY_NOT_TESTED");
  await asCloudFunction("SELECT public.record_payment_gateway_test(1, 'zaincash', true)", []);
  await owner.setPaymentGatewayEnabled("zaincash", true);
  await owner.setPaymentGatewayEnabled("zaincash", false);   // the owner leaves it off, so the next run starts the same
  assert.equal((await zaincash()).enabled, false);
});

test("saving and testing go only through the payment-gateway cloud function, never on a shop PC", { skip }, async () => {
  const onShopPc = supabaseSettings(await dev.owner(1), () => {});
  assert.equal((await onShopPc.business()).payments, null, "the shop PC does not show the card");
  assert.equal(await code(onShopPc.savePaymentGateway({ provider: "zaincash", testMode: true, settings: { client_id: "758055f4a8044779" }, secret: "abcdefgh" })), "CLOUD_ONLY");
  assert.equal(await code(onShopPc.testPaymentGateway("zaincash")), "CLOUD_ONLY");
  assert.equal(await code(owner.testPaymentGateway("zaincash")), "LOGIN_AGAIN", "no login on this device: nothing is sent");
});
