// shared/services/supabase/payment-gateway.int.test.ts — the payment-gateway cloud function's own code (handler.ts) and the
// payment sweep's (payment-sweep/sweep.ts), on the development copy of the cloud database (dev-cloud.int.ts) and the providers'
// real test servers, with the logins their documentation publishes (ONLINE PAYMENT GATEWAY RULE; NO DUMMY DATA RULE: the rows are
// made by the real functions, the payments by ZainCash's and Qi Card's own test servers). Adam's business (2), so the Riva tests
// that run at the same time (payments.int.test.ts, late-payments.int.test.ts) never see these accounts.
// What a real evening does: Adam saves ZainCash and Qi Card in Settings; Sara sits at table 7, pays with ZainCash, comes back
// unpaid, then pays with Qi Card; every "Try again" gets only its own try back. What production refuses: a test account, saved,
// checked or used (TEST_PAYMENTS_OFF, owner 2026-12-13). What fails unforeseen is written to the developer's log.
// Skipped without the development cloud database, or where this machine cannot reach the providers or they block it (TESTS RUN
// ON ANY MACHINE).
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseSettings } from "./settings.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { supabaseCustomers } from "./customers.ts";
import { supabaseCorrections } from "./corrections.ts";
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
// reached: it answered, and not with its firewall's "Sorry, you have been blocked" page (403, a web page), which a machine's
// address can get (ZainCash's, 2026-12-19); then every call from here is refused and none of these tests can be tried
const reaches = (url: string) => fetch(url, { method: "POST", signal: AbortSignal.timeout(8000) })
  .then((r) => !(r.status === 403 && (r.headers.get("content-type") ?? "").includes("text/html")), () => false);
const reach = cloudSkip ? false : (await reaches(`${ZAINCASH_TEST_URL}/oauth2/token`)) && (await reaches(`${QICARD_TEST_URL}/payment`));
const skip = cloudSkip || (reach ? false : "ZainCash's or Qi Card's test server cannot be reached from this machine, or blocks it");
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
/** Adam's Qi Card account on its test server, saved and switched on, as Settings does: what each Qi Card test needs, so it
 *  stands alone (ZainCash's test server refuses its published test logins since 2026-12-18, so the first test saves nothing). */
async function qicardOn() {
  await owner.savePaymentGateway({ provider: "qicard", testMode: true, settings: QICARD, secret: QICARD_SECRET });
  await owner.setPaymentGatewayEnabled("qicard", true);
}
/** A connection whose read of a payment secret gives the wrong password: what a password changed at the provider meanwhile does,
 *  so the provider's real test server refuses the call. */
const wrongSecret = (also?: (text: string) => Promise<void>): Db => ({
  query: async (text, params) => {
    const r = await cloud.functionsDb.query(text, params);
    await also?.(text);
    return text.includes("vault.decrypted_secrets") ? r.map((row) => ({ ...row, secret: "not-the-password" })) : r;
  },
  begin: (run) => cloud.functionsDb.begin(run),
});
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
  await sara.auth.sendCode(email, "ar");
  await sara.auth.verifyCode(email, cloud.codeFor(email)!);
  await sara.auth.register(`Sara Ali ${Date.now()}`, "Sara");   // her own name each run: closing on her debt makes her Adam's customer
  // the same login, as the app sends it to the function (Authorization: Bearer)
  const login = createClient(cloud.url, cloud.publishableKey, { auth: { persistSession: false } });
  await sendEmailCode(login, email, undefined, "ar");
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

  // production: the test account is not used. The try is left as it is (only the provider's answer ends a try, owner
  // 2026-12-15): it has no page, so it holds the bill only its first minute (fn_online_payment_holds)
  const p = await ask(production(), saraToken, { action: "start", idBusiness: ADAM, choice: "custom", amount: 1000, requestKey: newRequestKey(),
    language: "en", provider: "zaincash" });
  assert.deepEqual(p, { status: 503, body: { code: "PAYMENTS_UNAVAILABLE" } });
  const [none] = await tries();
  assert.deepEqual([none.status, none.provider_ref], ["pending", null], "no provider answered: nothing marked");
  await cloud.admin.query("UPDATE public.customer_online_payment SET created_at = now() - interval '2 minutes' WHERE id_business = $1 AND id = $2",
    [ADAM, none.id]);   // its minute passes: it holds nothing, and Sara's next tap is free
});

/** The cloud functions' connection, with a database so slow that Qi Card's id is saved two minutes after the tap (time cannot
 *  pass in a test: the try's start is moved back just before the save, as the database tests do). */
const slowSave: () => Db = () => ({
  query: (text, params) => cloud.functionsDb.query(text, params),
  begin: (run) => cloud.functionsDb.begin((q) => run(async (text, params) => {
    if (text.includes("set_online_payment_ref")) {
      await cloud.admin.query("UPDATE public.customer_online_payment SET created_at = now() - interval '2 minutes' WHERE id_business = $1 AND id = $2",
        [params![0], params![1]]);
    }
    return q(text, params);
  })),
});

// 0317. Before: the page was given however late, while the try had stopped holding the bill after its first minute, so Ali
// could already be paying the same money; and a try whose start broke held the table 15 minutes.
test("a payment page that would come over a minute late is not given, and Sara's next tap pays", { skip }, async () => {
  await qicardOn();
  const slow = paymentGateway({ db: slowSave(), url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: true });
  assert.deepEqual(await ask(slow, saraToken, { action: "start", idBusiness: ADAM, choice: "custom", amount: 1000, requestKey: newRequestKey(),
    language: "en", provider: "qicard" }), { status: 409, body: { code: "PAYMENT_TRY_FAILED" } }, "no Qi Card page for Sara");
  const [late] = await tries();
  assert.deepEqual([late.provider, late.status, late.provider_ref], ["qicard", "pending", null],
    "without Qi Card's id, and not marked: only the provider's answer ends a try; it no longer holds the bill");
  // the app makes a new tap after PAYMENT_TRY_FAILED: a new try, with Qi Card's own page
  const q = await sara.table.payOnline(ADAM, "custom", 1000, newRequestKey(), "en", "qicard");
  assert.ok(PAGE.qicard.test(q.redirectUrl), `Qi Card's own page: ${q.redirectUrl}`);
  const [next] = await tries();
  assert.notEqual(next.id, late.id);
  await finishTry(cloud.functionsDb, ADAM, Number(next.id), false, "FAILED", "api");
});

// Owner, 2026-12-15: only the provider's answer ends a try. Before, a failure of ours while starting marked the try failed,
// even when the same tap's other request had just given Sara its page. Example: Sara taps Pay, the reply is slow, she taps
// Try again; the first request opens Qi Card's page and she pays; the second cannot reach Qi Card and marks the try failed;
// Qi Card's "paid" is then ignored, and the 1,000 never reaches table 7's bill.
test("Try again beside the first tap: the second request's failure never ends the try the first gave a page", { skip }, async () => {
  await qicardOn();
  const paidBefore = (await bills.bill(bill)).paid;
  const body = { action: "start", idBusiness: ADAM, choice: "custom", amount: 1000, requestKey: newRequestKey(), language: "en", provider: "qicard" };
  let first: Awaited<ReturnType<typeof ask>> | undefined;
  // the second request reads the try while it has no page yet; the first one (the same tap, the same try) then runs to the
  // end and gives Sara Qi Card's page; the second one then fails on our side (production takes no test account)
  const second = paymentGateway({ db: {
    query: async (text, params) => {
      const r = await cloud.functionsDb.query(text, params);
      if (!first && text.includes("SELECT p.provider_ref, p.status FROM public.customer_online_payment")) {
        first = await ask(paymentGateway({ db: cloud.functionsDb, url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: true }), saraToken, body);
      }
      return r;
    },
    begin: (run) => cloud.functionsDb.begin(run),
  }, url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: false });
  assert.deepEqual(await ask(second, saraToken, body), { status: 503, body: { code: "PAYMENTS_UNAVAILABLE" } });
  assert.equal(first?.status, 200);
  assert.ok(PAGE.qicard.test(String(first?.body.redirect_url)), "the first request gave Sara Qi Card's page");
  const [t] = await tries();
  assert.deepEqual([t.status, !!t.provider_ref], ["pending", true], "the second request's failure changed nothing");
  // Sara pays on that page: Qi Card's answer is recorded, and the bill shows it
  assert.equal(await finishTry(cloud.functionsDb, ADAM, Number(t.id), true, "SUCCESS", "api"), "paid");
  assert.equal((await bills.bill(bill)).paid - paidBefore, 1000, "table 7's bill shows Sara's 1,000");
});

// Before: a "Try again" that reached the provider while the first tap was still waiting on it got a second payment page, then
// set_online_payment_ref refused it (the first had saved its page): the customer read an unclear error, and the developer's
// log got a "critical" entry for a normal retry. Example: Sara's Pay is slow, she taps Try again; both reach Qi Card.
test("Try again beside the first tap, both at the provider: the slower one says the payment was already started", { skip }, async () => {
  await qicardOn();
  for (const t of await tries()) if (t.status === "pending") await finishTry(cloud.functionsDb, ADAM, Number(t.id), false, "test over", "api");
  const body = { action: "start", idBusiness: ADAM, choice: "custom", amount: 1000, requestKey: newRequestKey(), language: "en", provider: "qicard" };
  const gateway = (db: Db) => paymentGateway({ db, url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: true });
  const startFailures = async () => (await logged("api")).filter((l) => l.details?.action === "start");
  const logBefore = (await startFailures()).length;
  let first: Awaited<ReturnType<typeof ask>> | undefined;
  // the second request reads the try while it has no page yet; the first one (the same tap, the same try) then runs to the
  // end and saves Qi Card's page; the second one then gets its own page from Qi Card, and cannot save it
  const second = gateway({
    query: async (text, params) => {
      const r = await cloud.functionsDb.query(text, params);
      if (!first && text.includes("SELECT p.provider_ref, p.status FROM public.customer_online_payment")) first = await ask(gateway(cloud.functionsDb), saraToken, body);
      return r;
    },
    begin: (run) => cloud.functionsDb.begin(run),
  });
  assert.deepEqual(await ask(second, saraToken, body), { status: 409, body: { code: "PAYMENT_STARTED" } });
  assert.equal(first?.status, 200);
  assert.ok(PAGE.qicard.test(String(first?.body.redirect_url)), "the first request gave Sara Qi Card's page");
  const [t] = await tries();
  assert.deepEqual([t.status, !!t.provider_ref], ["pending", true], "the try keeps the first request's page");
  assert.equal((await startFailures()).length, logBefore, "nothing new in the developer's log: a retry is not a failure");
  await finishTry(cloud.functionsDb, ADAM, Number(t.id), false, "test over", "api");
});

// Before: when the provider gave this request no page, it answered GATEWAY_UNREACHABLE without looking at the try again, while
// the same tap's other request had saved its page meanwhile (FastPay's and ZainCash's order number is the try's own, so the
// second start may be refused). Example: Sara taps Pay with FastPay, the reply is slow, she taps Try again; she reads "FastPay
// didn't answer" while her page is open, and her next tap says the payment was already started.
test("Try again beside the first tap, refused at the provider: it says the payment was already started, not that the provider didn't answer", { skip }, async () => {
  await qicardOn();
  for (const t of await tries()) if (t.status === "pending") await finishTry(cloud.functionsDb, ADAM, Number(t.id), false, "test over", "api");
  const body = { action: "start", idBusiness: ADAM, choice: "custom", amount: 1000, requestKey: newRequestKey(), language: "en", provider: "qicard" };
  const gateway = (db: Db) => paymentGateway({ db, url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: true });
  let first: Awaited<ReturnType<typeof ask>> | undefined;
  // the second request reads the try while it has no page yet; the first one (the same tap, the same try) then runs to the end
  // and saves Qi Card's page; Qi Card then refuses the second one
  const second = gateway(wrongSecret(async (text) => {
    if (!first && text.includes("SELECT p.provider_ref, p.status FROM public.customer_online_payment")) first = await ask(gateway(cloud.functionsDb), saraToken, body);
  }));
  assert.deepEqual(await ask(second, saraToken, body), { status: 409, body: { code: "PAYMENT_STARTED" } }, "before: 502 GATEWAY_UNREACHABLE");
  assert.equal(first?.status, 200);
  assert.ok(PAGE.qicard.test(String(first?.body.redirect_url)), "the first request gave Sara Qi Card's page");
  const [t] = await tries();
  assert.deepEqual([t.status, !!t.provider_ref], ["pending", true], "the try keeps the first request's page");
  await finishTry(cloud.functionsDb, ADAM, Number(t.id), false, "test over", "api");
  // refused with no page saved by anyone: the provider really gave none, and Sara is told so
  assert.deepEqual(await ask(gateway(wrongSecret()), saraToken, { ...body, requestKey: newRequestKey() }), { status: 502, body: { code: "GATEWAY_UNREACHABLE" } });
});

test("the sweep asks the provider about a try left waiting, and writes what fails to the developer's log", { skip }, async () => {
  await sara.table.payOnline(ADAM, "custom", 1000, newRequestKey(), "en", "zaincash");
  const [w] = await tries();
  // Sara lost signal on ZainCash's page 5 minutes ago (the sweep asks tries 1 minute to 24 hours old, 0316). The counts are
  // not compared: the run also asks about every other business's tries on this database.
  await cloud.admin.query("UPDATE public.customer_online_payment SET created_at = now() - interval '5 minutes' WHERE id_business = $1 AND id = $2", [ADAM, w.id]);
  assert.equal((await sweep(cloud.functionsDb, {}, true, Date.now() + 20_000)).failed, false);
  assert.equal((await tries())[0].status, "pending", "ZainCash says not paid yet: nothing recorded");
  // one try whose account cannot be read: logged with the try, and the run goes on (the next minute: the run before marked it
  // asked, 0360, and time cannot pass in a test)
  await cloud.admin.query("UPDATE public.customer_online_payment SET asked_at = now() - interval '1 minute' WHERE id_business = $1 AND id = $2", [ADAM, w.id]);
  assert.equal((await sweep(brokenVault(), {}, true, Date.now() + 20_000)).failed, false);
  const mine = (await logged("cron_job")).filter((l) => String(l.record_id) === w.id);
  assert.deepEqual(mine.map((l) => [l.code, l.table_name, l.details?.function]), [["PROGRAM_ERROR", "customer_online_payment", "payment-sweep"]]);
});

// 0369. Before: a run listed up to 100 tries and marked them all asked, then stopped after 25 seconds; the ones it never reached
// stayed marked, and the oldest were never really asked. Example: Sara's 30,000 paid with ZainCash at 20:50, her phone dead; her
// friend paid it again in cash, and the sweep heard "paid" only at 23:30.
test("the sweep: a try its run never reached before its time ran out is first the next run", { skip }, async () => {
  await qicardOn();
  // on Qi Card's test server: ZainCash's refuses its published test logins since 2026-12-18
  await sara.table.payOnline(ADAM, "custom", 1000, newRequestKey(), "en", "qicard");
  const [w] = await tries();
  await cloud.admin.query("UPDATE public.customer_online_payment SET created_at = now() - interval '5 minutes', asked_at = NULL WHERE id_business = $1 AND id = $2",
    [ADAM, w.id]);
  // a run whose time is already up: it lists Sara's try (and marks it), but asks nothing
  assert.equal((await sweep(cloud.functionsDb, {}, true, Date.now() - 1)).failed, false);
  const asked = async () => (await cloud.admin.query("SELECT asked_at FROM public.customer_online_payment WHERE id_business = $1 AND id = $2",
    [ADAM, w.id])).rows[0].asked_at;
  assert.equal(await asked(), null, "given back, never asked: first the next run (before 0369, marked asked)");
  // a run that reaches it marks it asked
  assert.equal((await sweep(cloud.functionsDb, {}, true, Date.now() + 20_000)).failed, false);
  assert.notEqual(await asked(), null, "asked: marked");
  await finishTry(cloud.functionsDb, ADAM, Number(w.id), false, "test over", "api");
});

// 0370. Before: a try was asked about with the business's account as it is now, so a try paid into an account the owner
// replaced was looked for in the new one and never reached the bill; 0359 refused another account only for an hour after a try
// began, while a try is asked about for 24 hours. Example: Sara pays 30,000 at 20:25 into Riva's Qi Card account on its test
// server; at 21:40 Riva saves her live one; Sara's try must still be asked at the test server.
test("the owner switches the account while Sara pays: her try is still started, asked and finished with the account she paid into", { skip }, async () => {
  await qicardOn();   // on Qi Card's test server
  const paidBefore = (await bills.bill(bill)).paid;
  await sara.table.payOnline(ADAM, "custom", 1000, newRequestKey(), "en", "qicard");
  const [w] = await tries();
  assert.ok(w.provider_ref, "Qi Card gave Sara its page");
  await cloud.admin.query("UPDATE public.customer_online_payment SET created_at = now() - interval '5 minutes', asked_at = NULL WHERE id_business = $1 AND id = $2",
    [ADAM, w.id]);
  const account = async () => (await cloud.admin.query(`SELECT g.is_test_mode, g.secret_id, s.name, s.decrypted_secret FROM public.business_payment_gateway g
      JOIN vault.decrypted_secrets s ON s.id = g.secret_id WHERE g.id_business = $1 AND g.provider = 'qicard'`, [ADAM])).rows[0];
  const kept = async () => (await cloud.admin.query(`SELECT p.gateway_is_test_mode, p.gateway_secret_id, s.name, s.decrypted_secret
      FROM public.customer_online_payment p JOIN vault.decrypted_secrets s ON s.id = p.gateway_secret_id WHERE p.id_business = $1 AND p.id = $2`,
    [ADAM, w.id])).rows[0];
  const before_ = await account();
  assert.deepEqual(await kept(), { gateway_is_test_mode: true, gateway_secret_id: before_.secret_id, name: before_.name, decrypted_secret: QICARD_SECRET },
    "her try kept the account she pays into");

  // Adam switches to his live account while Sara is on Qi Card's page (its live server, here, is the test one: the only one a
  // test can reach), through the function as Settings calls it (before 0370: PAYMENTS_IN_PROGRESS for an hour)
  const withLive = paymentGateway({ db: cloud.functionsDb, url: cloud.url, anon: cloud.publishableKey, live: { qicard: QICARD_TEST_URL }, testPayments: true });
  assert.deepEqual(await ask(withLive, ownerToken, { action: "save", provider: "qicard", testMode: false, settings: QICARD, secret: QICARD_SECRET }),
    { status: 200, body: { ok: true, is_enabled: true } });
  const live = await account();
  assert.equal(live.is_test_mode, false, "new payments go to the live account");
  assert.notEqual(live.secret_id, before_.secret_id, "with a secret of its own");
  assert.equal(live.name, before_.name, "which takes the account's name in the Vault");
  assert.match((await kept()).name, /\/until\//, "the old secret is kept, renamed");
  assert.deepEqual({ ...(await kept()), name: "" }, { gateway_is_test_mode: true, gateway_secret_id: before_.secret_id, name: "", decrypted_secret: QICARD_SECRET },
    "her try still names the test account and its secret");

  // Sara comes back to the app: asked at the test server, where she pays (not paid yet). With the live account it would have
  // been asked at a server this function does not know (no live address), and answered PAYMENTS_UNAVAILABLE
  const back = paymentGateway({ db: cloud.functionsDb, url: cloud.url, anon: cloud.publishableKey, live: {}, testPayments: true });
  assert.deepEqual(await ask(back, saraToken, { action: "confirm", idBusiness: ADAM, id: Number(w.id) }), { status: 200, body: { status: "pending" } });

  // Sara paid on Qi Card's page (no test can pay there: Qi Card's answer about her payment, at the test server only); the sweep
  // asks her try with the account she paid into, and the bill gets it. Asked with the live account, it would stay waiting (no live
  // address in this run).
  assert.equal((await sweep(cloud.functionsDb, {}, true, Date.now() + 20_000, qicardSays({ [w.provider_ref!]: [200, { status: "SUCCESS", amount: 1000, currency: "IQD" }] }))).failed, false);
  assert.equal((await tries()).find((t) => t.id === w.id)!.status, "paid");
  assert.equal((await bills.bill(bill)).paid - paidBefore, 1000, "table 7's bill shows the 1,000 paid, once");
  // and back to the test account, without typing the secret again: another account, so another new secret
  assert.deepEqual(await ask(withLive, ownerToken, { action: "save", provider: "qicard", testMode: true, settings: QICARD }),
    { status: 200, body: { ok: true, is_enabled: true } });
  const again = await account();
  assert.deepEqual([again.is_test_mode, again.decrypted_secret, again.name], [true, QICARD_SECRET, before_.name]);
  assert.ok(![before_.secret_id, live.secret_id].includes(again.secret_id), "a third secret");

  assert.deepEqual((await kept()).gateway_secret_id, before_.secret_id, "and the try still names the account it was paid into");
});

// 0370. Before: another account renamed only the secret the account's row named; after two saves that crossed, the row named a
// secret already renamed while an unused one held the account's name in the Vault, so every later change of account failed
// (PAYMENTS_UNAVAILABLE) for good. Example: Adam saves his live Qi Card account on his laptop and, two seconds later, taps
// Check and save on his phone, which still shows the test one; next month he cannot change his Terminal ID.
test("two saves of one account cross: the next change of account is still saved", { skip }, async () => {
  await qicardOn();
  const project = { url: cloud.url, anon: cloud.publishableKey, live: { qicard: QICARD_TEST_URL }, testPayments: true };
  const laptop = paymentGateway({ db: cloud.functionsDb, ...project });
  const save = (fn: (req: Request) => Promise<Response>, testMode: boolean) =>
    ask(fn, ownerToken, { action: "save", provider: "qicard", testMode, settings: QICARD, secret: QICARD_SECRET });
  // the phone read the account, and the laptop's save lands before the phone's own
  let crossed = false;
  const phone = paymentGateway({ ...project, db: { query: (text, params) => cloud.functionsDb.query(text, params),
    begin: async (run) => {
      if (!crossed) { crossed = true; assert.equal((await save(laptop, false)).status, 200); }
      return cloud.functionsDb.begin(run);
    } } });
  assert.equal((await save(phone, true)).status, 200);
  const account = async () => (await cloud.admin.query(`SELECT g.is_test_mode, s.name FROM public.business_payment_gateway g
      JOIN vault.secrets s ON s.id = g.secret_id WHERE g.id_business = $1 AND g.provider = 'qicard'`, [ADAM])).rows[0];
  const crossedNow = await account();
  assert.equal(crossedNow.is_test_mode, true, "the latest save is the account");
  assert.match(crossedNow.name, /\/until\//, "on a secret already renamed, while the laptop's holds the name");

  assert.deepEqual(await save(laptop, false), { status: 200, body: { ok: true, is_enabled: true } });
  const after_ = await account();
  assert.equal(after_.is_test_mode, false);
  assert.doesNotMatch(after_.name, /\/until\//, "the new account's secret took the name");
});

/** Qi Card's answers about some of Sara's tries, where no test can make them happen (a customer paying or failing on Qi Card's
 *  page, or a payment Qi Card no longer knows); every other call reaches the real test servers. */
const qicardSays = (answers: Record<string, [number, unknown]>): typeof fetch => async (input, init) => {
  const url = input instanceof Request ? input.url : String(input);
  for (const [ref, [status, body]] of Object.entries(answers)) {
    if (url === `${QICARD_TEST_URL}/payment/${encodeURIComponent(ref)}/status`) return Response.json(body, { status });
  }
  return fetch(input, init);
};

// 0316. Before: a payment Qi Card did not know (403, code 12) stopped every other payment of the account, every run, and a
// payment was asked about for 60 minutes only. Example: Sara's 1,000 paid at 19:30 is never recorded, because the newest try,
// one Qi Card does not know, is asked first.
test("the sweep: one payment Qi Card does not know never stops the others; a failure is recorded at once", { skip }, async () => {
  await qicardOn();
  const paidBefore = (await bills.bill(bill)).paid;
  // Sara's four Qi Card tries, each started on Qi Card's real page; then each made as old as the story needs (never asked yet,
  // so each is due whatever its age, 0360)
  const ages = [100, 90, 30, 2], ids: string[] = [];
  for (const _ of ages) { await sara.table.payOnline(ADAM, "custom", 1000, newRequestKey(), "en", "qicard"); ids.push((await tries())[0].id); }
  for (const [i, m] of ages.entries()) {
    await cloud.admin.query("UPDATE public.customer_online_payment SET created_at = now() - make_interval(secs => $3) WHERE id_business = $1 AND id = $2",
      [ADAM, ids[i], m * 60]);
  }
  const ref = async (id: string) => (await tries()).find((t) => t.id === id)!.provider_ref!;
  const [d100, a90, b30, c2] = await Promise.all(ids.map(ref));
  const r = await sweep(cloud.functionsDb, {}, true, Date.now() + 20_000, qicardSays({
    [c2]: [403, { error: { code: 12, description: "Payment with provided paymentId not found." } }],   // asked first: newest
    [b30]: [200, { status: "FAILED" }],          // a wrong PIN 30 minutes ago: failed is final (owner, 2026-12-15)
    [a90]: [200, { status: "SUCCESS", amount: 1000, currency: "IQD" }],   // paid 90 minutes ago, while Qi Card could not answer
    [d100]: [200, { status: "FAILED" }],         // failed 100 minutes ago
  }));
  assert.equal(r.failed, false);
  const status = async (id: string) => (await cloud.admin.query("SELECT status, failure_reason FROM public.customer_online_payment WHERE id_business = $1 AND id = $2",
    [ADAM, id])).rows[0];
  assert.deepEqual(await status(ids[3]), { status: "pending", failure_reason: null }, "not known to Qi Card: left waiting, and the run went on");
  assert.deepEqual(await status(ids[2]), { status: "failed", failure_reason: "FAILED" }, "failed 30 minutes ago: recorded at once, off the list (before 0360, left pending for an hour)");
  assert.deepEqual(await status(ids[1]), { status: "paid", failure_reason: null }, "paid 90 minutes ago: recorded (before 0316, never asked)");
  assert.deepEqual(await status(ids[0]), { status: "failed", failure_reason: "FAILED" }, "failed over an hour ago: recorded, off the list");
  assert.equal((await bills.bill(bill)).paid - paidBefore, 1000, "table 7's bill shows the 1,000 paid, once");
});

// 0319, ONLINE PAYMENT GATEWAY RULE point 12 (owner, 2026-12-13). Before: a debt was paid only at the cashier, and a payment
// made after the bill closed reached no bill and no debt.
test("Sara pays her debt online, from Account: Qi Card's page, then it goes on her debt, never on the closed bill (0319)", { skip }, async () => {
  await qicardOn();
  for (const t of await tries()) if (t.status === "pending") await finishTry(cloud.functionsDb, ADAM, Number(t.id), false, "test over", "api");
  // what is left of table 7 goes on Sara, once she said yes with a phone Adam's may call
  const open = await bills.bill(bill), owed = open.finalTotal - open.paid;
  const [seat] = (await bills.debts(bill)).people;
  const asked = await bills.askDebt(seat.idJoin, owed);
  await sara.account.addContact("07701230000");
  const [phone] = await sara.account.contacts();
  await sara.account.answerDebtRequest((await sara.account.debtRequests()).find((d) => d.id === asked)!, true, phone.id);
  await bills.close(newRequestKey(), bill, { way: "split", debts: [{ debtRequest: asked, amount: owed }], writeOff: 0, note: "" });
  const mine = async () => (await sara.account.debts()).find((d) => d.idBusiness === ADAM)!;
  const debt = await mine();
  assert.deepEqual([debt.stillOwed, debt.status, debt.payMethods.includes("qicard")], [owed, "confirmed", true], "Account offers Qi Card for it");

  const key = newRequestKey();
  const q = await sara.account.payDebt(debt, 1000, key, "ar", "qicard");
  assert.ok(PAGE.qicard.test(q.redirectUrl), `Qi Card's own page: ${q.redirectUrl}`);
  const [t] = await tries();
  assert.deepEqual([t.provider, t.status, !!t.provider_ref], ["qicard", "pending", true]);
  assert.equal(await code(sara.account.payDebt(debt, 1000, key, "ar", "qicard")), "PAYMENT_STARTED", "the same tap again: never a second page");
  assert.equal(await code(sara.account.payDebt(debt, owed, newRequestKey(), "ar", "qicard")), "OVERPAY", "the 1,000 on its way is counted: all of it is more than is left");
  assert.deepEqual(await sara.table.confirmOnline(ADAM, Number(t.id)), { status: "pending" }, "back from the page without paying: still waiting");

  // Qi Card says paid: a card debt payment on Sara, by no staff member; the closed bill still balances
  assert.equal(await finishTry(cloud.functionsDb, ADAM, Number(t.id), true, "SUCCESS", "api"), "paid");
  assert.equal((await mine()).stillOwed, owed - 1000, "her debt went down by 1,000");
  const closed = await bills.bill(bill);
  assert.equal(closed.finalTotal - closed.paid, 0, "the closed bill's paid never moved");
  const [row] = (await cloud.admin.query(`SELECT r.type, r.payment_method, r.amount::int AS amount, r.id_staff FROM public.reservation_transaction r
      JOIN public.customer_online_payment p ON p.id_business = r.id_business AND p.id_reservation_transaction = r.id
     WHERE p.id_business = $1 AND p.id = $2`, [ADAM, t.id])).rows;
  assert.deepEqual(row, { type: "debt_payment", payment_method: "card", amount: 1000, id_staff: null });

  // the rest: Sara pays it on Qi Card's page while the cashier takes it in cash; the online one reaches no row, and Corrections
  // says whose debt it was, never only table 7 (0321)
  const rest = owed - 1000;
  await sara.account.payDebt(await mine(), null, newRequestKey(), "ar", "qicard");
  const [t2] = (await tries()).filter((x) => x.status === "pending");
  const [{ bc }] = (await cloud.admin.query("SELECT id_business_customer::int AS bc FROM public.customer_online_payment WHERE id_business = $1 AND id = $2",
    [ADAM, t2.id])).rows;
  await supabaseCustomers(await cloud.owner(ADAM), () => {}).payDebt(newRequestKey(), bc, bill, rest, base, "cash");
  assert.equal(await finishTry(cloud.functionsDb, ADAM, Number(t2.id), true, "SUCCESS", "api"), "paid");
  assert.equal((await mine()).stillOwed, 0, "paid once: never less than nothing");
  const corrections = supabaseCorrections(await cloud.owner(ADAM), () => {});
  const ov = (await corrections.overpaidBills()).find((p) => p.idBill === bill)!;
  assert.ok(ov, "overpayment appears on the debt's reservation (0425)");
  assert.equal(ov.overpaid, rest);
  assert.ok(ov.note?.includes("Sara Ali"), "overpayment note names Sara Ali");
  await corrections.refundOverpayment(newRequestKey(), bill, rest, "card", base, "returned in Qi Card");
  await sara.account.removeContact(phone.id);
});
