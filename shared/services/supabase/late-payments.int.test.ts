// shared/services/supabase/late-payments.int.test.ts — the Corrections service's online payments on no bill (0303, ONLINE PAYMENT
// GATEWAY RULE point 10) on real rows (NO DUMMY DATA RULE), on the development copy of the cloud database (dev-cloud.int.ts), as a
// real evening goes: Sara sits at Riva's table, sends two burgers and pays 1,000 and then 500 IQD with FastPay; while she is on
// FastPay's page the cashier closes the table with cash; FastPay then says paid, so both payments reach no bill. Riva's waiter
// (who may make corrections) sees them on Corrections and gives the 1,000 back in cash (the drawer goes down) and the 500 through
// FastPay's own app (the drawer does not move); a second tap is refused, and Adam sees nothing. FastPay, not ZainCash: the test
// files run at the same time, and payments.int.test.ts switches Riva's ZainCash off and on. The payment-gateway cloud
// function's steps are done as it does them: start_online_payment with the customer's own login, then set_online_payment_ref and
// finish_online_payment as the role fasolya_payments (FastPay itself is tested in cloud/functions/payment-gateway/gateway.test.ts,
// the function's own code in payment-gateway.int.test.ts; here the secret's id is only an id). Skipped without the development
// cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseCorrections } from "./corrections.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { sendEmailCode, verifyEmailCode } from "./email-code.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import type { CorrectionsDb } from "../corrections.ts";
import type { BillsDb } from "../bills.ts";
import type { CustomerServices } from "../customer.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const RIVA = 1, BURGER = 1001;   // sql_test/01_two_businesses.sql
let cloud: DevCloud, bills: BillsDb, waiter: CorrectionsDb, adam: CorrectionsDb, sara: CustomerServices, saraLogin: SupabaseClient;
let base = 0;

/** What the payment-gateway cloud function does as the role fasolya_payments, in one transaction. */
async function asPayments(sql: string, args: unknown[]) {
  await cloud.admin.query("BEGIN");
  try {
    await cloud.admin.query("SET LOCAL ROLE fasolya_payments");
    const r = await cloud.admin.query(sql, args);
    await cloud.admin.query("COMMIT");
    return r.rows[0];
  } catch (e) { await cloud.admin.query("ROLLBACK"); throw e; }
}
const drawer = async () => Number((await cloud.admin.query(
  "SELECT balance FROM public.business_summary WHERE id_business = $1 AND id_currency = $2", [RIVA, base])).rows[0]?.balance ?? 0);

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  const owner = await cloud.owner(RIVA);
  bills = supabaseBills(owner, () => {});
  waiter = supabaseCorrections(await cloud.waiter("riva"), () => {});
  adam = supabaseCorrections(await cloud.owner(2), () => {});
  base = (await bills.floor()).base.id;
  // Riva's FastPay, saved as the cloud function saves it once FastPay accepted the logins, then switched on by the owner
  const idOwner = (await cloud.admin.query("SELECT id FROM public.staff WHERE id_business = $1 AND is_admin", [RIVA])).rows[0].id as number;
  await asPayments("SELECT public.save_payment_gateway($1, $2, 'fastpay', $3::jsonb, true, $4::uuid, 'Pefp')",
    [RIVA, idOwner, JSON.stringify({ store_id: "riva_store_1" }), randomUUID()]);
  const on = await owner.rpc("set_payment_gateway_enabled", { p_provider: "fastpay", p_is_enabled: true });
  assert.equal(on.error, null);
  // Sara signs up in the customer app; the same login, held as the payment-gateway function holds the caller's
  const email = `sara.late.${Date.now()}@test.io`;
  sara = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  await sara.auth.sendCode(email, "ar");
  await sara.auth.verifyCode(email, cloud.codeFor(email)!);
  await sara.auth.register("Sara Ali", "Sara");
  saraLogin = createClient(cloud.url, cloud.publishableKey, { auth: { persistSession: false } });
  await sendEmailCode(saraLogin, email, undefined, "ar");
  await verifyEmailCode(saraLogin, email, cloud.codeFor(email)!);
});
after(async () => {
  if (skip) return;
  try {
    const owner = await cloud.owner(RIVA);
    await owner.rpc("set_payment_gateway_enabled", { p_provider: "fastpay", p_is_enabled: false });   // the next run starts the same
    if ((await sara.auth.current())?.profile) await sara.account.deleteAccount();
  } finally { await cloud.close(); }
});

test("paid online after the bill closed: Corrections lists it, and each is given back once, in cash or through FastPay", { skip }, async () => {
  const place = (await bills.floor()).places.find((p) => p.number === 5)?.id ?? await bills.addPlace(newRequestKey(), 5, null);
  const bill = await bills.openBill(newRequestKey(), place, "on_site");
  await bills.send(newRequestKey(), bill, [{ idProduct: BURGER, quantity: 2 }]);
  await sara.table.join(RIVA, bill, (await bills.bill(bill)).joinToken);
  const total = (await bills.bill(bill)).finalTotal;
  assert.ok(total >= 1500, "two burgers cost more than both payments");

  // Sara pays 1,000 and 500 with FastPay; FastPay gives each try its id
  const tries: number[] = [];
  for (const amount of [1000, 500]) {
    const r = await saraLogin.rpc("start_online_payment", { p_request_key: randomUUID(), p_id_business: RIVA, p_choice: "custom", p_amount: amount, p_provider: "fastpay" });
    assert.equal(r.error, null, `start ${amount}`);
    const id = Number((r.data as { id: number }).id);
    await asPayments("SELECT public.set_online_payment_ref($1, $2, $3)", [RIVA, id, `fp-late-${id}`]);
    tries.push(id);
  }
  // her friend pays the whole bill in cash while she is still on FastPay's page
  await bills.close(newRequestKey(), bill, { way: "payment", amount: total, idCurrency: base, method: "cash", change: 0 });
  for (const id of tries) assert.equal((await asPayments("SELECT public.finish_online_payment($1, $2, true, 'SUCCESS') AS r", [RIVA, id])).r.status, "paid");

  const late = (await waiter.latePayments()).filter((p) => tries.includes(p.id));
  assert.deepEqual(late.map((p) => ({ ...p, paidAt: p.paidAt instanceof Date })), [500, 1000].map((amount, i) => ({ id: tries[1 - i], amount,
    idCurrency: base, provider: "fastpay", paidAt: true, idBill: bill, orderType: "on_site", placeNumber: 5, nickname: "Sara",
    idDebtCustomer: null, debtCustomerName: null })), "newest first: a bill's, no debt's customer (0321)");
  assert.deepEqual((await adam.latePayments()).filter((p) => tries.includes(p.id)), [], "Adam never sees Riva's");
  assert.equal(await code(adam.giveBack(newRequestKey(), tries[0], true)), "NOT_FOUND");

  // the 1,000 in cash: the drawer goes down once, a "Try again" with the same key gives the same answer
  const before_ = await drawer(), key = newRequestKey();
  await waiter.giveBack(key, tries[0], true);
  assert.equal(await drawer(), before_ - 1000);
  await waiter.giveBack(key, tries[0], true);
  assert.equal(await drawer(), before_ - 1000, "the same tap again: once");
  assert.equal(await code(waiter.giveBack(newRequestKey(), tries[0], false)), "PAYMENT_ALREADY_GIVEN_BACK", "another tablet's tap");
  // the 500 through FastPay's own app: nothing leaves the drawer
  await waiter.giveBack(newRequestKey(), tries[1], false);
  assert.equal(await drawer(), before_ - 1000);
  assert.deepEqual((await waiter.latePayments()).filter((p) => tries.includes(p.id)), [], "both gone from Corrections");
  assert.deepEqual((await cloud.admin.query("SELECT status FROM public.customer_online_payment WHERE id = ANY($1) ORDER BY id", [tries])).rows.map((r) => r.status),
    ["refunded", "refunded"]);
});
