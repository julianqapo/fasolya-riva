// shared/services/supabase/payment-gateway.int.test.ts — the payment-gateway cloud function's own code (handler.ts) and the
// payment sweep's (payment-sweep/sweep.ts), on the development copy of the cloud database (dev-cloud.int.ts) and the providers'
// real test servers, with the logins their documentation publishes (ONLINE PAYMENT GATEWAY RULE; NO DUMMY DATA RULE: the rows are
// made by the real functions, the payments by ZainCash's and Qi Card's own test servers). Adam's business (2), so the Riva tests
// that run at the same time (payments.int.test.ts, late-payments.int.test.ts) never see these accounts.
// What a real evening does: Adam saves ZainCash and Qi Card in Settings; Sara sits at table 7, pays with ZainCash, comes back
// unpaid, then pays with Qi Card; every "Try again" gets only its own try back. What production refuses: a test account, saved,
// checked or used (TEST_PAYMENTS_OFF, owner 2026-12-13). What fails unforeseen is written to the developer's log.
// Skipped without the development cloud database, or where this machine cannot reach the providers (TESTS RUN ON ANY MACHINE).
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseSettings } from "./settings.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { createClient } from "@supabase/supabase-js";
import { sendEmailCode, verifyEmailCode } from "./email-code.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import type { SettingsDb } from "../settings.ts";
import type { BillsDb } from "../bills.ts";
import type { CustomerServices } from "../customer.ts";
import type { Db } from "../../../cloud/functions/payment-gateway/db.ts";
import { paymentGateway } from "../../../cloud/functions/payment-gateway/handler.ts";
import { finishTry } from "../../../cloud/functions/payment-gateway/finish.ts";
import { PAGE, QICARD_TEST_URL, ZAINCASH_TEST_URL } from "../../../cloud/functions/payment-gateway/gateway.ts";
import { sweep } from "../../../cloud/functions/payment-sweep/sweep.ts";

const ADAM = 2, BURGER = 1001, TABLE = 7;   // sql_test/01_two_businesses.sql
// the providers' published test logins (ZainCash's developer documentation, Qi Card's developers-gate sandbox)
const ZAINCASH = { client_id: "758055f4a8044779a35f6ceb69f858b3" }, ZAINCASH_SECRET = "bibLCGTxVAig5To3OLLKPJQMlRR7Pefp";
const QICARD = { terminal_id: "237984", username: "paymentgatewaytest" }, QICARD_SECRET = "WHaNFE5C3qlChqNbAzH4";
const reaches = (url: string) => fetch(url, { method: "POST", signal: AbortSignal.timeout(8000) }).then(() => true, () => false);
const reach = cloudSkip ? false : (await reaches(`${ZAINCASH_TEST_URL}/oauth2/token`)) && (await reaches(`${QICARD_TEST_URL}/payment`));
const skip = cloudSkip || (reach ? false : "ZainCash's or Qi Card's test server cannot be reached from this machine");
const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

let cloud: DevCloud, owner: SettingsDb, bills: BillsDb, sara: CustomerServices, ownerToken: string, saraToken: string;
let bill = 0, base = 0, since: Date;

/** The same function as production runs it (testPayments false: not the development project), on this database. */
const production = () => paymentGateway({ db: cloud.functionsDb, url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: false });
/** A request as a page sends it, to a function: its status and its answer. */
async function ask(fn: (req: Request) => Promise<Response>, token: string, body: object) {
  const r = await fn(new Request("http://127.0.0.1/functions/v1/payment-gateway", { method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" }, body: JSON.stringify(body) }));
  return { status: r.status, body: await r.json() as Record<string, unknown> };
}
/** The cloud functions' connection, broken on the one statement that reads a payment secret: what a failure nobody foresaw does. */
const brokenVault: () => Db = () => ({
  query: async (text, params) => { if (text.includes("vault.decrypted_secrets")) throw new Error("the Vault did not answer"); return cloud.functionsDb.query(text, params); },
  begin: (run) => cloud.functionsDb.begin(run),
});
/** Sara's tries at Adam's, newest first. */
const tries = async () => (await cloud.admin.query(`SELECT p.id, p.status, p.provider_ref, g.provider FROM public.customer_online_payment p
    JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
   WHERE p.id_business = $1 AND p.id_reservation = $2 ORDER BY p.id DESC`, [ADAM, bill])).rows as { id: string; status: string; provider_ref: string | null; provider: string }[];
/** The developer's log since the test began, for Adam. */
const logged = async (source: string) => (await cloud.admin.query(`SELECT error_code AS code, table_name, record_id, error_details AS details FROM public.system_error_log
   WHERE id_business = $1 AND error_source = $2 AND created_at >= $3 ORDER BY id`, [ADAM, source, since])).rows;

before(async () => {
  if (skip) return;
  since = new Date();
  cloud = await startDevCloud();
  ownerToken = await cloud.ownerToken(ADAM);
  owner = supabaseSettings(await cloud.owner(ADAM), () => {}, { url: `${cloud.url}/functions/v1`, key: cloud.publishableKey, token: async () => ownerToken });
  bills = supabaseBills(await cloud.owner(ADAM), () => {});
  base = (await bills.floor()).base.id;
  // Sara signs up in the customer app and sits at Adam's table 7, which sends a burger
  const email = `sara.gateway.${Date.now()}@test.io`;
  sara = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  await sara.auth.sendCode(email);
  await sara.auth.verifyCode(email, cloud.codeFor(email)!);
  await sara.auth.register("Sara Ali", "Sara");
  // the same login, as the app sends it to the function (Authorization: Bearer)
  const login = createClient(cloud.url, cloud.publishableKey, { auth: { persistSession: false } });
  await sendEmailCode(login, email, undefined);
  await verifyEmailCode(login, email, cloud.codeFor(email)!);
  saraToken = (await login.auth.getSession()).data.session!.access_token;
  const place = (await bills.floor()).places.find((p) => p.number === TABLE)?.id ?? await bills.addPlace(newRequestKey(), TABLE, null);
  bill = await bills.openBill(newRequestKey(), place, "on_site");
  await bills.send(newRequestKey(), bill, [{ idProduct: BURGER, quantity: 1 }]);
  await sara.table.join(ADAM, bill, (await bills.bill(bill)).joinToken);
});
after(async () => {
  if (skip) return;
  try {
    for (const t of await tries()) if (t.status === "pending") await finishTry(cloud.functionsDb, ADAM, Number(t.id), false, "test over", "api");
    const left = await bills.bill(bill).catch(() => null);
    if (left && left.finalTotal - left.paid > 0) {
      await bills.close(newRequestKey(), bill, { way: "payment", amount: left.finalTotal - left.paid, idCurrency: base, method: "cash", change: 0 });
    }
    for (const p of ["zaincash", "qicard"] as const) await owner.setPaymentGatewayEnabled(p, false).catch(() => undefined);   // the next run starts the same
    if ((await sara.auth.current())?.profile) await sara.account.deleteAccount();
  } finally { await cloud.close(); }
});

test("Settings: the owner's logins are saved only once the provider accepts them; production takes no test account", { skip }, async () => {
  const count = async () => Number((await cloud.admin.query("SELECT count(*) FROM public.business_payment_gateway WHERE id_business = $1", [ADAM])).rows[0].count);
  const before_ = await count();
  // production: a test account is never saved (owner, 2026-12-13: a Qi Card account left on its test server took Qi Card's
  // published test card as money)
  assert.deepEqual(await ask(production(), ownerToken, { action: "save", provider: "qicard", testMode: true, settings: QICARD, secret: QICARD_SECRET }),
    { status: 400, body: { code: "TEST_PAYMENTS_OFF" } });
  assert.equal(await count(), before_, "nothing saved");

  assert.equal(await code(owner.savePaymentGateway({ provider: "zaincash", testMode: true, settings: ZAINCASH, secret: "wrongSecretValue123" })), "GATEWAY_REFUSED");
  assert.equal(await code(owner.savePaymentGateway({ provider: "qicard", testMode: true, settings: { ...QICARD, terminal_id: "٢٣٧٩٨٤" }, secret: QICARD_SECRET })),
    "INVALID_VALUE", "0315: Arabic digits never reach Qi Card");
  await owner.savePaymentGateway({ provider: "zaincash", testMode: true, settings: ZAINCASH, secret: ZAINCASH_SECRET });
  await owner.savePaymentGateway({ provider: "qicard", testMode: true, settings: QICARD, secret: QICARD_SECRET });
  // the secret is in the Vault, only its last 4 on the account, and the account is the owner's to read back
  const vault = (await cloud.admin.query(`SELECT g.provider, g.secret_last4, s.decrypted_secret FROM public.business_payment_gateway g
      JOIN vault.decrypted_secrets s ON s.id = g.secret_id WHERE g.id_business = $1 ORDER BY g.provider`, [ADAM])).rows;
  assert.deepEqual(vault, [{ provider: "qicard", secret_last4: "AzH4", decrypted_secret: QICARD_SECRET },
    { provider: "zaincash", secret_last4: "Pefp", decrypted_secret: ZAINCASH_SECRET }]);
  assert.deepEqual((await owner.business()).payments!.map((g) => [g.provider, g.testMode, g.checkPassed]).sort(),
    [["qicard", true, true], ["zaincash", true, true]]);
  assert.equal(await code(owner.testPaymentGateway("zaincash")), "OK", "Test connection asks ZainCash again");
  // production: a test account saved before is never checked either
  assert.deepEqual(await ask(production(), ownerToken, { action: "test", provider: "zaincash" }), { status: 400, body: { code: "TEST_PAYMENTS_OFF" } });
  for (const p of ["zaincash", "qicard"] as const) await owner.setPaymentGatewayEnabled(p, true);
});

test("Sara pays: ZainCash's page, then Qi Card's; each tap gets back only its own try, and production uses no test account", { skip }, async () => {
  const key1 = newRequestKey();
  const z = await sara.table.payOnline(ADAM, "custom", 1000, key1, "en", "zaincash");
  assert.ok(PAGE.zaincash.test(z.redirectUrl), `ZainCash's own page: ${z.redirectUrl}`);
  const [zc] = await tries();
  assert.deepEqual([zc.provider, zc.status, !!zc.provider_ref], ["zaincash", "pending", true]);
  assert.deepEqual(await sara.table.confirmOnline(ADAM, Number(zc.id)), { status: "pending" }, "back from the page without paying: still waiting");

  // the same tap again: the try already has its page, never a second one, and never "someone at your table" (fix 7)
  assert.equal(await code(sara.table.payOnline(ADAM, "custom", 1000, key1, "en", "zaincash")), "PAYMENT_STARTED");
  // the same tap with another provider: refused, and nothing new saved (0314; before, ZainCash's try was started at Qi Card)
  assert.equal(await code(sara.table.payOnline(ADAM, "custom", 1000, key1, "en", "qicard")), "REQUEST_KEY_REUSED");
  assert.equal((await tries()).length, 1);

  // an unexpected failure while asking about it: Sara reads that it failed, the developer's log has it
  const broken = paymentGateway({ db: brokenVault(), url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: true });
  assert.deepEqual(await ask(broken, saraToken, { action: "confirm", idBusiness: ADAM, id: Number(zc.id) }), { status: 500, body: { code: "PAYMENTS_UNAVAILABLE" } });
  const [log] = await logged("api");
  assert.deepEqual([log?.code, log?.table_name, String(log?.record_id), log?.details?.function], ["PROGRAM_ERROR", "customer_online_payment", zc.id, "payment-gateway"]);

  // ZainCash says no: the same tap says the try ended, a new tap pays with Qi Card on Qi Card's own page
  await finishTry(cloud.functionsDb, ADAM, Number(zc.id), false, "FAILED", "api");
  assert.equal(await code(sara.table.payOnline(ADAM, "custom", 1000, key1, "en", "zaincash")), "PAYMENT_TRY_FAILED");
  const q = await sara.table.payOnline(ADAM, "custom", 1000, newRequestKey(), "en", "qicard");
  assert.ok(PAGE.qicard.test(q.redirectUrl), `Qi Card's own page: ${q.redirectUrl}`);
  const [qi] = await tries();
  assert.deepEqual([qi.provider, qi.status, !!qi.provider_ref], ["qicard", "pending", true]);
  assert.deepEqual(await sara.table.confirmOnline(ADAM, Number(qi.id)), { status: "pending" });
  await finishTry(cloud.functionsDb, ADAM, Number(qi.id), false, "FAILED", "api");

  // production: the test account is not used; the try ends at once, so the next tap is free
  const p = await ask(production(), saraToken, { action: "start", idBusiness: ADAM, choice: "custom", amount: 1000, requestKey: newRequestKey(),
    language: "en", provider: "zaincash" });
  assert.deepEqual(p, { status: 503, body: { code: "PAYMENTS_UNAVAILABLE" } });
  assert.equal((await tries())[0].status, "failed", "the try production could not start is over");
});

test("the sweep asks the provider about a try left waiting, and writes what fails to the developer's log", { skip }, async () => {
  await sara.table.payOnline(ADAM, "custom", 1000, newRequestKey(), "en", "zaincash");
  const [w] = await tries();
  // Sara lost signal on ZainCash's page 5 minutes ago (the sweep asks tries 1 to 60 minutes old)
  await cloud.admin.query("UPDATE public.customer_online_payment SET created_at = now() - interval '5 minutes' WHERE id_business = $1 AND id = $2", [ADAM, w.id]);
  assert.deepEqual(await sweep(cloud.functionsDb, {}, true, Date.now() + 20_000), { paid: 0, failed: false });
  assert.equal((await tries())[0].status, "pending", "ZainCash says not paid: only paid is recorded");
  // one try whose account cannot be read: logged with the try, and the run goes on
  assert.deepEqual(await sweep(brokenVault(), {}, true, Date.now() + 20_000), { paid: 0, failed: false });
  const mine = (await logged("cron_job")).filter((l) => String(l.record_id) === w.id);
  assert.deepEqual(mine.map((l) => [l.code, l.table_name, l.details?.function]), [["PROGRAM_ERROR", "customer_online_payment", "payment-sweep"]]);
});
