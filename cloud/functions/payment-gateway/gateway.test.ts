// cloud/functions/payment-gateway/gateway.test.ts — the payment-gateway cloud function's rules (gateway.ts): only a save or
// test of ZainCash, FastPay or Qi Card is read, each with exactly its provider's well-formed settings and a secret; the live server only once it is known; what ZainCash's
// answer to a login means, against a stand-in for ZainCash (its server holds no business's data), and, where this machine
// reaches it, against ZainCash's real test server with the logins its documentation publishes (skipped elsewhere: TESTS RUN
// ON ANY MACHINE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { DEV_PROJECT as APP_DEV_PROJECT, testPaymentsAllowed as appTakesTestPayments } from "../../../shared/services/settings.ts";
import { paymentGateway } from "./handler.ts";
import { finishTry, finishTryResult } from "./finish.ts";
import { DEV_PROJECT, PAGE, testPaymentsAllowed, baseOf, dbCode, FASTPAY_LIVE_URL, FASTPAY_TEST_URL, fastpayCheck, fastpayOrder, fastpayStart, fastpayStatus, last4, paidMatches, paidOf, QICARD_TEST_URL, qicardCheck,
  qicardStart, qicardStatus, readAsk, vaultName, ZAINCASH_TEST_URL, zaincashBase, zaincashCheck, zaincashStart, zaincashStatus, zaincashToken } from "./gateway.ts";

test("a save or test is read strictly, with exactly its provider's settings", () => {
  assert.deepEqual(readAsk({ action: "save", provider: "zaincash", testMode: true, settings: { client_id: " 758055f4a8044779 " }, secret: "bibLCGTxVAig5To3" }),
    { action: "save", provider: "zaincash", testMode: true, settings: { client_id: "758055f4a8044779" }, secret: "bibLCGTxVAig5To3" });
  assert.deepEqual(readAsk({ action: "save", provider: "zaincash", testMode: false, settings: { client_id: "758055f4a8044779" } }),
    { action: "save", provider: "zaincash", testMode: false, settings: { client_id: "758055f4a8044779" }, secret: null }, "no secret: keep the saved one");
  assert.deepEqual(readAsk({ action: "save", provider: "fastpay", testMode: true, settings: { store_id: " 749347_291 " }, secret: "store-password" }),
    { action: "save", provider: "fastpay", testMode: true, settings: { store_id: "749347_291" }, secret: "store-password" });
  assert.deepEqual(readAsk({ action: "save", provider: "qicard", testMode: true, settings: { terminal_id: "237984", username: "paymentgatewaytest" }, secret: "WHaNFE5C3qlChqNbAzH4" }),
    { action: "save", provider: "qicard", testMode: true, settings: { terminal_id: "237984", username: "paymentgatewaytest" }, secret: "WHaNFE5C3qlChqNbAzH4" });
  assert.deepEqual(readAsk({ action: "test", provider: "zaincash" }), { action: "test", provider: "zaincash" });
  assert.deepEqual(readAsk({ action: "test", provider: "fastpay" }), { action: "test", provider: "fastpay" });
  for (const bad of [null, [], "save", {}, { action: "save", provider: "zaincash", testMode: true, clientId: "758055f4a8044779" },
    { action: "save", provider: "qicard", testMode: true, clientId: "758055f4a8044779" },
    { action: "save", provider: "paypal", testMode: true, settings: { client_id: "758055f4a8044779" } },
    { action: "save", provider: "fastpay", testMode: true, settings: { store_id: "x" } },
    { action: "save", provider: "fastpay", testMode: true, settings: { store_id: "749347_291", client_id: "758055f4a8044779" } },
    { action: "save", provider: "qicard", testMode: true, settings: { terminal_id: "237984" } },
    { action: "save", provider: "qicard", testMode: true, settings: { terminal_id: "23\n7984", username: "u" } },
    // 0315: a header and a Basic login carry plain characters only, so Arabic digits never reached Qi Card
    { action: "save", provider: "qicard", testMode: true, settings: { terminal_id: "٢٣٧٩٨٤", username: "paymentgatewaytest" } },
    { action: "save", provider: "qicard", testMode: true, settings: { terminal_id: "237984", username: "ريفا" } },
    { action: "save", provider: "zaincash", testMode: "yes", settings: { client_id: "758055f4a8044779" } },
    { action: "save", provider: "zaincash", testMode: true, settings: { client_id: "short" } },
    { action: "save", provider: "zaincash", testMode: true, settings: { client_id: "7580 55f4a8044779" } },
    { action: "save", provider: "zaincash", testMode: true, settings: { client_id: "758055f4a8044779" }, secret: "has a space" },
    { action: "save", provider: "zaincash", testMode: true, settings: { client_id: "758055f4a8044779" }, secret: "1234567" },
    { action: "save", provider: "zaincash", testMode: true, settings: { client_id: "758055f4a8044779" }, secret: 12345678 },
    { action: "save", provider: "zaincash", testMode: true, settings: { client_id: "758055f4a8044779" }, secret: "x".repeat(201) },
    { action: "delete", provider: "zaincash" }]) assert.equal(readAsk(bad), null, JSON.stringify(bad));
});

test("a customer's Pay online and its confirmation are read strictly (0296)", () => {
  const key = "4d7cf471-9255-4915-a73a-f48bda04290d";
  assert.deepEqual(readAsk({ action: "start", idBusiness: 1, choice: "mine", requestKey: key, language: "syr", provider: "zaincash" }),
    { action: "start", idBusiness: 1, choice: "mine", amount: null, requestKey: key, language: "ar", provider: "zaincash" }, "Syriac readers get the Arabic page");
  assert.deepEqual(readAsk({ action: "start", idBusiness: 1, choice: "custom", amount: 5000, requestKey: key, language: "ku", provider: "zaincash" }),
    { action: "start", idBusiness: 1, choice: "custom", amount: 5000, requestKey: key, language: "ku", provider: "zaincash" });
  assert.equal((readAsk({ action: "start", idBusiness: 1, choice: "full", requestKey: key, provider: "fastpay" }) as { provider: string }).provider, "fastpay");
  assert.deepEqual(readAsk({ action: "start", idBusiness: 1, choice: "full", amount: 999, requestKey: key, provider: "zaincash" }),
    { action: "start", idBusiness: 1, choice: "full", amount: null, requestKey: key, language: "en", provider: "zaincash" }, "an amount counts only for custom");
  assert.deepEqual(readAsk({ action: "confirm", idBusiness: 1, id: 7 }), { action: "confirm", idBusiness: 1, id: 7 });
  for (const bad of [{ action: "start", idBusiness: 1, choice: "full", requestKey: key },
    { action: "start", idBusiness: 1, choice: "custom", requestKey: key, provider: "zaincash" }, { action: "start", idBusiness: 1, choice: "custom", amount: 10.5, requestKey: key, provider: "zaincash" },
    { action: "start", idBusiness: 1, choice: "custom", amount: -5, requestKey: key, provider: "zaincash" }, { action: "start", idBusiness: 1, choice: "all", requestKey: key, provider: "zaincash" },
    { action: "start", idBusiness: "1", choice: "full", requestKey: key, provider: "zaincash" }, { action: "start", idBusiness: 1, choice: "full", requestKey: "x", provider: "zaincash" },
    { action: "confirm", idBusiness: 1 }, { action: "confirm", idBusiness: 0, id: 1 },
    { action: "start", idBusiness: 1, choice: "full", requestKey: key, provider: "cash" }]) assert.equal(readAsk(bad), null, JSON.stringify(bad));
});

test("a customer's payment of a debt is read strictly (0319)", () => {
  const key = "4d7cf471-9255-4915-a73a-f48bda04290d";
  assert.deepEqual(readAsk({ action: "start_debt", idBusiness: 1, idDebt: 9, requestKey: key, language: "ar", provider: "qicard" }),
    { action: "start_debt", idBusiness: 1, idDebt: 9, amount: null, requestKey: key, language: "ar", provider: "qicard" }, "no amount: all of it");
  assert.deepEqual(readAsk({ action: "start_debt", idBusiness: 1, idDebt: 9, amount: 4000, requestKey: key, provider: "zaincash" }),
    { action: "start_debt", idBusiness: 1, idDebt: 9, amount: 4000, requestKey: key, language: "en", provider: "zaincash" }, "a part");
  for (const bad of [{ action: "start_debt", idBusiness: 1, idDebt: 9, requestKey: key },
    { action: "start_debt", idBusiness: 1, requestKey: key, provider: "zaincash" }, { action: "start_debt", idBusiness: 1, idDebt: 0, requestKey: key, provider: "zaincash" },
    { action: "start_debt", idBusiness: 1, idDebt: 9, amount: 10.5, requestKey: key, provider: "zaincash" }, { action: "start_debt", idBusiness: 1, idDebt: 9, amount: 0, requestKey: key, provider: "zaincash" },
    { action: "start_debt", idBusiness: 1, idDebt: 9, amount: "500", requestKey: key, provider: "zaincash" }, { action: "start_debt", idBusiness: 1, idDebt: 9, requestKey: "x", provider: "zaincash" },
    { action: "start_debt", idBusiness: 1, idDebt: 9, requestKey: key, provider: "cash" }]) assert.equal(readAsk(bad), null, JSON.stringify(bad));
});

test("starting a payment and asking about it read ZainCash's real answers (as its test server gave them)", async () => {
  const start = zaincash(200, { status: "SUCCESS", transactionDetails: { transactionId: "4d7cf471-9255-4915-a73a-f48bda04290d", orderId: "1-7" },
    redirectUrl: "https://pg-uat.zaincash.iq/transaction/pay?id=4d7cf471&token=x" });
  assert.deepEqual(await zaincashStart(ZAINCASH_TEST_URL, "tok", { orderId: "1-7", amount: 18000, language: "ar", successUrl: "https://go.fasolya.com/riva/table/?paid=7",
    failureUrl: "https://go.fasolya.com/riva/table/?paid=7" }, start.fetcher), { transactionId: "4d7cf471-9255-4915-a73a-f48bda04290d",
    redirectUrl: "https://pg-uat.zaincash.iq/transaction/pay?id=4d7cf471&token=x" });
  assert.equal(start.sent[0].url, `${ZAINCASH_TEST_URL}/api/v2/payment-gateway/transaction/init`);
  assert.equal(await zaincashStart(ZAINCASH_TEST_URL, "tok", { orderId: "1", amount: 1, language: "en", successUrl: "x", failureUrl: "x" },
    zaincash(200, { status: "SUCCESS", transactionDetails: { transactionId: "a" }, redirectUrl: "https://evil.example/pay" }).fetcher), null,
    "the customer is only ever sent to a ZainCash page");
  assert.equal(await zaincashStart(ZAINCASH_TEST_URL, "tok", { orderId: "1", amount: 1, language: "en", successUrl: "x", failureUrl: "x" }, zaincash(400, {}).fetcher), null);
  assert.deepEqual(await zaincashStatus(ZAINCASH_TEST_URL, "tok", "a", zaincash(200, { status: "PENDING" }).fetcher), { state: "pending", status: "PENDING" });
  assert.deepEqual(await zaincashStatus(ZAINCASH_TEST_URL, "tok", "a", zaincash(200, { status: "SUCCESS" }).fetcher), { state: "paid", status: "SUCCESS" });
  assert.equal(await zaincashStatus(ZAINCASH_TEST_URL, "tok", "a", zaincash(500, {}).fetcher), null);
  assert.deepEqual(["SUCCESS", "FAILED", "EXPIRED", "OTP_SENT", "PENDING", "REFUNDED", ""].map(paidOf),
    ["paid", "failed", "failed", "pending", "pending", "pending", "pending"]);
});

test("the test server always; the live one only once ZainCash gave it", () => {
  assert.equal(zaincashBase(true, undefined), ZAINCASH_TEST_URL);
  assert.equal(zaincashBase(false, undefined), null);
  assert.equal(zaincashBase(false, ""), null);
  assert.equal(zaincashBase(false, "http://pg-api.zaincash.iq"), null, "never plain http");
  assert.equal(zaincashBase(false, "https://pg-api.zaincash.iq/"), "https://pg-api.zaincash.iq");
  assert.equal(zaincashBase(false, "https://pg-api.zaincash.iq/oauth2"), null, "only the server's address");
});

test("the secret's last 4, its Vault name, a database refusal's code", () => {
  assert.equal(last4("bibLCGTxVAig5To3OLLKPJQMlRR7Pefp"), "Pefp");
  assert.equal(vaultName(901, "zaincash"), "payment_gateway/901/zaincash");
  assert.equal(dbCode({ detail: '{"code" : "BUSINESS_CLOSED", "table" : "business", "id" : 901}' }), "BUSINESS_CLOSED");
  assert.equal(dbCode({ detail: "not json" }), null);
  assert.equal(dbCode(new Error("x")), null);
});

/** A stand-in for ZainCash's login door: answers `status` with `body`, and keeps what it was sent. */
function zaincash(status: number, body: unknown) {
  const sent: { url: string; form: URLSearchParams }[] = [];
  const fetcher = (async (url: string, init: RequestInit) => {
    sent.push({ url, form: new URLSearchParams(String(init.body)) });
    return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
  }) as unknown as typeof fetch;
  return { fetcher, sent };
}

test("what ZainCash's answer means", async () => {
  const ok = zaincash(200, { access_token: "eyJ...", token_type: "Bearer", expires_in: 3600 });
  assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "758055f4a8044779", "secret12", ok.fetcher), "ok");
  assert.equal(ok.sent[0].url, `${ZAINCASH_TEST_URL}/oauth2/token`);
  assert.deepEqual(Object.fromEntries(ok.sent[0].form), { grant_type: "client_credentials", client_id: "758055f4a8044779",
    client_secret: "secret12", scope: "payment:read payment:write" });
  for (const s of [400, 401, 403]) assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "a".repeat(8), "b".repeat(8), zaincash(s, { error: "invalid_client" }).fetcher), "refused", String(s));
  for (const [s, b] of [[500, {}], [502, null], [200, {}], [200, { access_token: "" }]] as const)
    assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "a".repeat(8), "b".repeat(8), zaincash(s, b).fetcher), "unreachable", `${s} ${JSON.stringify(b)}`);
  const down = (async () => { throw new TypeError("network"); }) as unknown as typeof fetch;
  assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "a".repeat(8), "b".repeat(8), down), "unreachable", "no answer is never \"refused\"");
});

// Since 2026-12-18 ZainCash's test server refuses the test merchant its documentation publishes, so its tests wait until it
// accepts them again (owner, 2026-12-18). Why: a server we cannot change failed every commit's check (CLAUDE.md section 0,
// point 12). The answers we read from ZainCash are still tested above, against its documentation.
const ZAINCASH_TEST_LOGINS_REFUSED = "ZainCash's test server refuses its published test logins since 2026-12-18: skipped until it accepts them again";

// ZainCash's own test server, with the test merchant its documentation publishes (docs.zaincash.iq): the real door accepts
// them and refuses a wrong secret. Skipped where this machine cannot reach it.
test("ZainCash's real test server accepts its published test logins and refuses a wrong secret", { skip: ZAINCASH_TEST_LOGINS_REFUSED }, async (t) => {
  const reach = await fetch(`${ZAINCASH_TEST_URL}/oauth2/token`, { method: "POST", signal: AbortSignal.timeout(8000) }).then(() => true, () => false);
  if (!reach) { t.skip("ZainCash's test server cannot be reached from here"); return; }
  assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "758055f4a8044779a35f6ceb69f858b3", "bibLCGTxVAig5To3OLLKPJQMlRR7Pefp"), "ok");
  assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "758055f4a8044779a35f6ceb69f858b3", "wrongSecretValue123"), "refused");
});

// What ZainCash's test server answers when a payment starts and when it is asked about one (its documentation shows no
// sample): printed so the shapes the customer's "Pay online" reads are the real ones. Skipped where it cannot be reached.
test("ZainCash's test server: a payment started and asked about (its answers printed)", { skip: ZAINCASH_TEST_LOGINS_REFUSED }, async (t) => {
  const base = ZAINCASH_TEST_URL;
  const reach = await fetch(`${base}/oauth2/token`, { method: "POST", signal: AbortSignal.timeout(8000) }).then(() => true, () => false);
  if (!reach) { t.skip("ZainCash's test server cannot be reached from here"); return; }
  const tokenRes = await fetch(`${base}/oauth2/token`, { method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "client_credentials", client_id: "758055f4a8044779a35f6ceb69f858b3",
      client_secret: "bibLCGTxVAig5To3OLLKPJQMlRR7Pefp", scope: "payment:read payment:write" }) });
  const token = await tokenRes.json() as Record<string, unknown>;
  console.log("ZAINCASH token keys", JSON.stringify(Object.keys(token)), "expires_in", token.expires_in);
  const init = await fetch(`${base}/api/v2/payment-gateway/transaction/init`, { method: "POST",
    headers: { Authorization: `Bearer ${token.access_token}`, "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ language: "en", externalReferenceId: crypto.randomUUID(), orderId: "fasolya-probe-1", serviceType: "Fasolya",
      amount: { value: 1000, currency: "IQD" }, redirectUrls: { successUrl: "https://go.fasolya.com/pay/ok", failureUrl: "https://go.fasolya.com/pay/no" } }) });
  const initBody = await init.text();
  console.log("ZAINCASH init", init.status, initBody.slice(0, 1500));
  let id: unknown = null;
  try { const j = JSON.parse(initBody); id = j.transactionId ?? j.id ?? j.data?.transactionId ?? j.data?.id ?? j.transactionDetails?.transactionId; } catch { /* printed */ }
  if (id) {
    const q = await fetch(`${base}/api/v2/payment-gateway/transaction/inquiry/${id}`, { headers: { Authorization: `Bearer ${token.access_token}`, Accept: "application/json" } });
    console.log("ZAINCASH inquiry", q.status, (await q.text()).slice(0, 1500));
  }
  assert.ok(init.status < 500, "ZainCash answered the start of a payment");
});

/** A provider's server for these tests: answers as its documentation says (it holds no business's data). */
const answering = (fn: (url: string, body: Record<string, unknown> | null, headers: Record<string, string>) => [number, unknown]) =>
  (async (url: string | URL | Request, init?: RequestInit) => {
    const [status, body] = fn(String(url), init?.body ? JSON.parse(String(init.body)) : null, (init?.headers ?? {}) as Record<string, string>);
    return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
  }) as typeof fetch;

test("FastPay: logins checked, a payment started and read, as its documentation answers", async () => {
  const seen: Record<string, unknown>[] = [];
  const fp = answering((url, body) => {
    seen.push({ url, ...body });
    if (body?.store_password !== "good-pass") return [200, { code: 422, messages: ["Invalid credentials"] }];
    if (url.endsWith("/initiation")) return [200, { code: 200, data: { redirect_uri: "https://staging-pgw.fast-pay.iq/pay?token=t" } }];
    if (body?.order_id === "fasolya1x7") return [200, { code: 200, data: { status: "Success", received_amount: 5000 } }];
    if (body?.order_id === "fasolya1x8") return [200, { code: 200, data: { status: "Cancel" } }];
    return [200, { code: 404, messages: ["Not found"] }];
  });
  assert.equal(await fastpayCheck(FASTPAY_TEST_URL, "749347_291", "good-pass", fp), "ok", "a store it knows: order not found");
  assert.equal(await fastpayCheck(FASTPAY_TEST_URL, "749347_291", "bad-pass", fp), "refused");
  assert.equal(await fastpayCheck(FASTPAY_TEST_URL, "749347_291", "good-pass", (async () => { throw new Error("down"); }) as typeof fetch), "unreachable");
  assert.equal(fastpayOrder(1, 7), "fasolya1x7");
  assert.match(fastpayOrder(123456789012, 9007199254740991), /^[a-z0-9]{8,32}$/, "8 to 32 letters and digits, whatever the ids");
  const started = await fastpayStart(FASTPAY_TEST_URL, "749347_291", "good-pass", { orderId: "fasolya1x7", amount: 5000, successUrl: "https://go.fasolya.com/riva/table/?paid=7", cancelUrl: "https://go.fasolya.com/riva/table/?paid=7" }, fp);
  assert.deepEqual(started, { ref: "fasolya1x7", redirectUrl: "https://staging-pgw.fast-pay.iq/pay?token=t" });
  const init = seen.find((x) => String(x.url).endsWith("/initiation"))!;
  assert.equal(init.bill_amount, 5000); assert.equal(init.currency, "IQD"); assert.equal(typeof init.cart, "string", "the cart goes as a JSON string");
  assert.deepEqual(await fastpayStatus(FASTPAY_TEST_URL, "749347_291", "good-pass", "fasolya1x7", fp), { state: "paid", status: "Success", amount: 5000 });
  assert.deepEqual(await fastpayStatus(FASTPAY_TEST_URL, "749347_291", "good-pass", "fasolya1x8", fp), { state: "failed", status: "Cancel" });
  assert.equal((await fastpayStatus(FASTPAY_TEST_URL, "749347_291", "good-pass", "fasolya1x9", fp))?.state, "pending", "not paid yet");
  const fake = answering(() => [200, { code: 200, data: { redirect_uri: "https://fast-pay.iq.evil.example/pay" } }]);
  assert.equal(await fastpayStart(FASTPAY_TEST_URL, "749347_291", "good-pass", { orderId: "fasolya1x7", amount: 5000, successUrl: "x", cancelUrl: "x" }, fake), null,
    "a page that is not FastPay's own is never given to the customer");
  assert.equal(await fastpayStart(FASTPAY_TEST_URL, "749347_291", "bad-pass", { orderId: "fasolya1x7", amount: 5000, successUrl: "x", cancelUrl: "x" }, fp), "refused",
    "bad FastPay credentials report refused, not unreachable");
  assert.equal(baseOf({ provider: "fastpay", testMode: false }, {}), FASTPAY_LIVE_URL);
});

test("Qi Card: logins checked, a payment started and read, as its documentation answers", async () => {
  let started: Record<string, unknown> | null = null;
  const qi = answering((url, body, h) => {
    if (url.endsWith("/payment") && body) started = body;
    if (h.Authorization !== `Basic ${btoa("paymentgatewaytest:WHaNFE5C3qlChqNbAzH4")}` || h["X-Terminal-Id"] !== "237984")
      return [400, { error: { code: 27, description: "BAD_CREDENTIALS" } }];
    if (url.endsWith("/payment") && body) return [200, { paymentId: "p-1", status: "CREATED", formUrl: "https://uat-sandbox-3ds.qi.iq/pay/p-1" }];
    if (url.includes("/payment/p-1/status")) return [200, { paymentId: "p-1", status: "SUCCESS", canceled: false }];
    if (url.includes("/payment/p-2/status")) return [200, { paymentId: "p-2", status: "CREATED", canceled: true }];
    return [404, { error: { code: 4, description: "PAYMENT_NOT_FOUND" } }];
  });
  assert.equal(await qicardCheck(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", qi), "ok");
  assert.equal(await qicardCheck(QICARD_TEST_URL, "237984", "paymentgatewaytest", "wrong-password", qi), "refused");
  assert.deepEqual(await qicardStart(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4",
    { requestId: "r", amount: 5000, language: "ar", finishUrl: "https://go.fasolya.com/riva/table/?paid=7" }, qi),
    { ref: "p-1", redirectUrl: "https://uat-sandbox-3ds.qi.iq/pay/p-1" });
  // no address for Qi Card's own "paid" notice (owner, 2026-12-13): the payment-gateway function answers only logins, so every
  // notice was refused; the customer's way back and the payment sweep ask Qi Card themselves
  assert.deepEqual(Object.keys(started!).sort(), ["amount", "currency", "finishPaymentUrl", "locale", "requestId"]);
  assert.equal((await qicardStatus(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", "p-1", qi))?.state, "paid");
  assert.equal((await qicardStatus(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", "p-2", qi))?.state, "failed", "cancelled");
  assert.equal(baseOf({ provider: "qicard", testMode: false }, {}), null, "no live server until the contract gives it");
});

// What Qi Card's sandbox really answers (measured 2026-12-13), unlike its documentation: a payment that does not exist is 403 with
// code 12, so right logins must not read as refused. Example: Riva saved her correct Qi Card logins and was told they were refused.
test("Qi Card: its sandbox's own answers, right logins ok, a wrong password or terminal refused", async () => {
  const qi = answering((_url, _body, h) => {
    if (h["X-Terminal-Id"] !== "237984") return [403, { error: { code: 9, description: "Unknown terminal" } }];
    if (h.Authorization !== `Basic ${btoa("paymentgatewaytest:WHaNFE5C3qlChqNbAzH4")}`)
      return [401, { error: { code: 27, description: "Authentication required: Incorrect credentials" } }];
    return [403, { error: { code: 12, description: "Payment with provided paymentId not found." } }];
  });
  assert.equal(await qicardCheck(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", qi), "ok");
  assert.equal(await qicardCheck(QICARD_TEST_URL, "237984", "paymentgatewaytest", "wrong-password", qi), "refused");
  assert.equal(await qicardCheck(QICARD_TEST_URL, "237984", "someone-else", "WHaNFE5C3qlChqNbAzH4", qi), "refused");
  assert.equal(await qicardCheck(QICARD_TEST_URL, "999999", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", qi), "refused");
});

// Before: any answer but "wrong logins" read as working. Example: Qi Card's live address set with a typo answers "page not
// found"; Riva's account was saved as checked, and every customer's Qi Card payment then failed.
test("Qi Card: only its \"payment not found\" means the logins work; any other answer is 'didn't answer', never 'ok'", async () => {
  const check = (status: number, body: unknown) => qicardCheck(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4",
    answering(() => [status, body]));
  assert.equal(await check(403, { error: { code: 12 } }), "ok", "its sandbox's not found");
  assert.equal(await check(404, { error: { code: 4, description: "PAYMENT_NOT_FOUND" } }), "ok", "its documentation's not found");
  assert.equal(await check(401, {}), "refused");
  assert.equal(await check(400, { error: { code: 27 } }), "refused", "wrong logins, whatever the status");
  assert.equal(await check(403, { error: { code: 9 } }), "refused", "an unknown terminal");
  for (const [status, body, why] of [[404, "<html>Not Found</html>", "a page that does not exist (an address with a typo)"],
    [404, { error: { code: 5 } }, "another 404"], [200, { status: "CREATED" }, "an answer about a payment it should not know"],
    [400, { error: { code: 2 } }, "a request it cannot read"], [429, {}, "too many questions"], [503, {}, "down"]] as const) {
    assert.equal(await check(status, body), "unreachable", why);
  }
});

// Qi Card's real sandbox, with the test logins its documentation publishes (developers-gate.qi.iq: sandbox-test). Skipped on a
// machine that cannot reach it (TESTS RUN ON ANY MACHINE).
test("Qi Card's real sandbox accepts its published test logins and refuses a wrong password", async (t) => {
  const reach = await fetch(`${QICARD_TEST_URL}/payment/x/status`, { signal: AbortSignal.timeout(8_000) }).then(() => true, () => false);
  if (!reach) return t.skip("Qi Card's sandbox cannot be reached from this machine");
  assert.equal(await qicardCheck(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4"), "ok");
  assert.equal(await qicardCheck(QICARD_TEST_URL, "237984", "paymentgatewaytest", "not-the-password"), "refused");
  assert.equal(await qicardCheck(QICARD_TEST_URL, "999999", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4"), "refused", "a wrong terminal");
});

// Test payments only on the development project and this computer (owner, 2026-12-13): on production a Qi Card account left on its
// test server let a customer pay with Qi Card's published test card, and the bill closed with no money taken.
test("test payments: the development project and this computer only, and the app agrees", () => {
  for (const [url, yes] of [[`https://${DEV_PROJECT}.supabase.co`, true], ["http://127.0.0.1:54321", true], ["http://localhost:3000", true],
    ["http://[::1]:8000", true], ["https://abcdefghijklmnopqrst.supabase.co", false], [`https://${DEV_PROJECT}.supabase.co.evil.io`, false],
    [`https://evil.io/${DEV_PROJECT}.supabase.co`, false], ["", false], ["not a url", false], [undefined, false]] as const) {
    assert.equal(testPaymentsAllowed(url), yes, String(url));
    assert.equal(appTakesTestPayments(url), yes, `the app: ${url}`);
  }
  assert.equal(APP_DEV_PROJECT, DEV_PROJECT, "shared/services/settings.ts names the same development project");
});

// 0302 trusted any address ending in the provider's name: payzaincash.iq is not ZainCash's.
test("a payment page is the provider's own address, and nothing else", () => {
  for (const [p, url, yes] of [["zaincash", "https://pg-api-uat.zaincash.iq/pay/1", true], ["zaincash", "https://zaincash.iq/x", true],
    ["zaincash", "https://payzaincash.iq/x", false], ["zaincash", "http://pg-api-uat.zaincash.iq/x", false], ["zaincash", "https://zaincash.iq.evil.io/x", false],
    ["fastpay", "https://staging-apigw-merchant.fast-pay.iq/pay", true], ["fastpay", "https://notfast-pay.iq/pay", false],
    ["qicard", "https://uat-sandbox-3ds.qi.iq/pay/p-1", true], ["qicard", "https://taxi.iq/pay", false], ["qicard", "https://evil.io/?u=https://qi.iq/", false]] as const)
    assert.equal(PAGE[p].test(url), yes, `${p} ${url}`);
});

// What Qi Card's sandbox answers (measured 2026-12-19): a page that ran out says EXPIRED, which its documentation does not list.
// Before, EXPIRED read as "still waiting": the sweep asked about a dead payment for 24 hours and it never showed failed. Example:
// Sara opens Qi Card's page at 20:00 and puts her phone down; the page runs out, and her try still waited at 20:00 the next day.
test("Qi Card: a page that ran out (EXPIRED) is failed, like a refused card (FAILED) or a wrong code (AUTHENTICATION_FAILED)", async () => {
  const says = (status: string) => answering(() => [200, { paymentId: "p-9", status, canceled: false, amount: 1000, currency: "IQD" }]);
  const state = (status: string) => qicardStatus(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", "p-9", says(status));
  for (const s of ["EXPIRED", "FAILED", "AUTHENTICATION_FAILED"]) assert.deepEqual(await state(s), { state: "failed", status: s, amount: 1000, currency: "IQD" }, s);
  for (const s of ["CREATED", "FORM_SHOWED"]) assert.deepEqual(await state(s), { state: "pending", status: s, amount: 1000, currency: "IQD" }, `${s}: the customer is on its page`);
  assert.deepEqual(await state("SUCCESS"), { state: "paid", status: "SUCCESS", amount: 1000, currency: "IQD" });
  const canceledSuccess = answering(() => [200, { paymentId: "p-9", status: "SUCCESS", canceled: true, amount: 1000, currency: "IQD" }]);
  assert.deepEqual(await qicardStatus(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", "p-9", canceledSuccess),
    { state: "failed", status: "CANCELED", amount: 1000, currency: "IQD" }, "canceled takes precedence over SUCCESS");
});

// 0316: a refusal about one payment leaves only it waiting; only no answer, or logins refused, stops the account for a sweep run.
// Before, Qi Card's "payment not found" (403, code 12) for one try stopped every other try of the account, every run.
test("a provider's refusal about one payment is 'still waiting'; no answer or refused logins is null", async () => {
  const qi = (status: number, body: unknown) => answering(() => [status, body]);
  const qiState = async (f: typeof fetch) => (await qicardStatus(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", "p-9", f));
  assert.deepEqual(await qiState(qi(403, { error: { code: 12, description: "Payment with provided paymentId not found." } })), { state: "pending", status: "NOT_FOUND" },
    "its sandbox's not found");
  assert.deepEqual(await qiState(qi(404, { error: { code: 4, description: "PAYMENT_NOT_FOUND" } })), { state: "pending", status: "NOT_FOUND" },
    "its documentation's not found");
  assert.deepEqual(await qiState(qi(400, { error: { code: 2 } })), { state: "pending", status: "HTTP_400" }, "an id it cannot read");
  for (const [status, body, why] of [[403, { error: { code: 9 } }, "an unknown terminal"], [401, { error: { code: 27 } }, "wrong logins"],
    [429, {}, "too many questions"], [503, {}, "down"]] as const) assert.equal(await qiState(qi(status, body)), null, why);
  const zc = (status: number, body: unknown) => answering(() => [status, body]);
  assert.deepEqual(await zaincashStatus(ZAINCASH_TEST_URL, "t", "x", zc(200, { err: { msg: "Incorrect transaction ID" } })), { state: "pending", status: "" },
    "ZainCash's answer for a transaction it does not know (its test server, 2026-12-13)");
  assert.deepEqual(await zaincashStatus(ZAINCASH_TEST_URL, "t", "x", zc(400, { title: "Bad Request" })), { state: "pending", status: "HTTP_400" });
  for (const status of [401, 403, 429, 500]) assert.equal(await zaincashStatus(ZAINCASH_TEST_URL, "t", "x", zc(status, {})), null, `HTTP ${status}`);
});

// The same, from Qi Card's and ZainCash's real test servers, where this machine reaches them (TESTS RUN ON ANY MACHINE).
test("the real test servers: a payment they do not know is 'still waiting', never 'no answer'", async (t) => {
  const reach = await fetch(`${QICARD_TEST_URL}/payment/x/status`, { signal: AbortSignal.timeout(8_000) }).then(() => true, () => false)
    && await fetch(`${ZAINCASH_TEST_URL}/oauth2/token`, { method: "POST", signal: AbortSignal.timeout(8_000) }).then(() => true, () => false);
  if (!reach) return t.skip("Qi Card's or ZainCash's test server cannot be reached from this machine");
  assert.deepEqual(await qicardStatus(QICARD_TEST_URL, "237984", "paymentgatewaytest", "WHaNFE5C3qlChqNbAzH4", crypto.randomUUID()),
    { state: "pending", status: "NOT_FOUND" });
  assert.equal(await qicardStatus(QICARD_TEST_URL, "237984", "paymentgatewaytest", "not-the-password", crypto.randomUUID()), null, "wrong logins");
  if (ZAINCASH_TEST_LOGINS_REFUSED) return t.skip(ZAINCASH_TEST_LOGINS_REFUSED);   // Qi Card's half above still runs
  const token = await zaincashToken(ZAINCASH_TEST_URL, "758055f4a8044779a35f6ceb69f858b3", "bibLCGTxVAig5To3OLLKPJQMlRR7Pefp");
  assert.ok(typeof token !== "string", "ZainCash's published test logins work");
  assert.equal((await zaincashStatus(ZAINCASH_TEST_URL, token.token, crypto.randomUUID()))?.state, "pending");
});

// NOTHING STOPS THE PROGRAM (CLAUDE.md section 9), 2026-12-23: the function checked only the size a request claims, then read
// it whole; a request sent in pieces claims none. The handler itself is called, with a database that must never be asked.
test("a request is read only up to 4 KB, also when it names no size; nothing is asked of the database", async () => {
  let asked = 0;
  const never = () => { asked++; return Promise.reject(new Error("the database was asked")); };
  const gateway = paymentGateway({ db: { query: never, begin: never }, url: "http://127.0.0.1:9", anon: "x", live: {}, testPayments: false });
  const post = (body: BodyInit) => gateway(new Request("https://cloud.test/functions/v1/payment-gateway",
    { method: "POST", headers: { authorization: "Bearer x" }, body, duplex: "half" } as RequestInit));
  let sent = 0, cancelled = false;
  const pieces = new ReadableStream<Uint8Array>({ pull(c) { if (sent++ < 100_000) c.enqueue(new Uint8Array(1024).fill(120)); else c.close(); },
    cancel() { cancelled = true; } });   // 100 MB sent in pieces
  const long = await post(pieces);
  assert.equal(long.status, 413);
  assert.deepEqual(await long.json(), { code: "INVALID_VALUE" });
  assert.ok(cancelled && sent < 10, "reading stops at the limit; the rest is never taken");
  for (const garbage of ["", "not json", "[]", "null", '{"action":"delete"}', "x".repeat(4096)]) {
    const r = await post(garbage);
    assert.equal(r.status, 400, JSON.stringify(garbage));
    assert.deepEqual(await r.json(), { code: "INVALID_VALUE" });
  }
  assert.equal((await post("x".repeat(4097))).status, 413, "one byte over the limit");
  assert.equal(asked, 0);
  const noAuth = await gateway(new Request("https://cloud.test/functions/v1/payment-gateway",
    { method: "POST", body: JSON.stringify({ action: "test", provider: "zaincash" }) }));
  assert.equal(noAuth.status, 401);
  assert.deepEqual(await noAuth.json(), { code: "LOGIN_AGAIN" });
});

test("provider status checks extract amount and currency and fail closed when missing, blank or mismatched", async () => {
  const zc = await zaincashStatus(ZAINCASH_TEST_URL, "tok", "a",
    zaincash(200, { status: "SUCCESS", amount: { value: 18000, currency: "IQD" } }).fetcher);
  assert.deepEqual(zc, { state: "paid", status: "SUCCESS", amount: 18000, currency: "IQD" });
  assert.equal(paidMatches(zc!, 18000), true);
  assert.equal(paidMatches(zc!, 20000), false, "amount mismatch refused");
  assert.equal(paidMatches({ state: "paid", status: "SUCCESS", amount: 18000, currency: "USD" }, 18000), false, "currency mismatch refused");
  assert.equal(paidMatches({ state: "paid", status: "SUCCESS" }, 18000), false, "omitted amount and currency refused");
  assert.equal(paidMatches({ state: "paid", status: "SUCCESS", amount: 18000 }, 18000), false, "omitted currency refused");
  assert.equal(paidMatches({ state: "paid", status: "SUCCESS", currency: "IQD" }, 18000), false, "omitted amount refused");
  assert.equal(paidMatches({ state: "paid", status: "SUCCESS", amount: Number.NaN, currency: "IQD" }, 18000), false, "non-finite amount refused");
  assert.equal(paidMatches({ state: "paid", status: "SUCCESS", amount: 18000, currency: "IQD" }, Number.NaN), false, "non-finite expectedAmount refused");
  assert.equal(paidMatches({ state: "paid", status: "SUCCESS", amount: 0, currency: "IQD" }, 0), false, "non-positive expectedAmount refused");

  const fp = await fastpayStatus(FASTPAY_TEST_URL, "s", "p", "fasolya1x7", (async () =>
    new Response(JSON.stringify({ code: 200, data: { status: "Success", received_amount: "15000", currency: "IQD" } }))) as unknown as typeof fetch);
  assert.deepEqual(fp, { state: "paid", status: "Success", amount: 15000, currency: "IQD" });
  assert.equal(paidMatches(fp!, 15000), true);
  assert.equal(paidMatches(fp!, 10000), false);

  // bill_amount takes precedence over fee-deducted received_amount so merchant fees never stall a valid payment
  const fpFee = await fastpayStatus(FASTPAY_TEST_URL, "s", "p", "fasolya1x7", (async () =>
    new Response(JSON.stringify({ code: 200, data: { status: "Success", bill_amount: "20000", received_amount: "19700", currency: "IQD" } }))) as unknown as typeof fetch);
  assert.deepEqual(fpFee, { state: "paid", status: "Success", amount: 20000, currency: "IQD" });
  assert.equal(paidMatches(fpFee!, 20000), true);
  assert.equal(paidMatches(fpFee!, 19700), false);

  // blank bill_amount falls through to received_amount instead of yielding undefined and bypassing verification
  const fpBlank = await fastpayStatus(FASTPAY_TEST_URL, "s", "p", "fasolya1x7", (async () =>
    new Response(JSON.stringify({ code: 200, data: { status: "Success", bill_amount: "", received_amount: "5000", currency: "IQD" } }))) as unknown as typeof fetch);
  assert.deepEqual(fpBlank, { state: "paid", status: "Success", amount: 5000, currency: "IQD" });
  assert.equal(paidMatches(fpBlank!, 5000), true);
  assert.equal(paidMatches(fpBlank!, 50000), false, "partial received_amount caught even when bill_amount is empty string");

  // malformed non-blank bill_amount does not silently fall through to received_amount
  const fpBad = await fastpayStatus(FASTPAY_TEST_URL, "s", "p", "fasolya1x7", (async () =>
    new Response(JSON.stringify({ code: 200, data: { status: "Success", bill_amount: "bad", received_amount: "5000", currency: "IQD" } }))) as unknown as typeof fetch);
  assert.equal(Number.isNaN(fpBad!.amount), true);
  assert.equal(paidMatches(fpBad!, 5000), false);

  const qi = await qicardStatus(QICARD_TEST_URL, "t", "u", "p", "p-1", (async () =>
    new Response(JSON.stringify({ paymentId: "p-1", status: "SUCCESS", canceled: false, amount: 25000, currency: "IQD" }))) as unknown as typeof fetch);
  assert.deepEqual(qi, { state: "paid", status: "SUCCESS", amount: 25000, currency: "IQD" });
  assert.equal(paidMatches(qi!, 25000), true);
  assert.equal(paidMatches(qi!, 25001), false);
});

test("finishTryResult preserves overpaid flag while finishTry keeps returning the status string", async () => {
  const fakeDb = (row: object) => ({
    query: async () => [],
    begin: async <T,>(run: (q: (text: string, params?: unknown[]) => Promise<Record<string, unknown>[]>) => Promise<T>) =>
      run(async (text) => (text.includes("finish_online_payment") ? [{ r: row }] : [])),
  });
  assert.deepEqual(await finishTryResult(fakeDb({ status: "paid", overpaid: true }), 1, 7, true, "SUCCESS", "api"),
    { status: "paid", overpaid: true });
  assert.deepEqual(await finishTryResult(fakeDb({ status: "paid", overpaid: false }), 1, 7, true, "SUCCESS", "api"),
    { status: "paid", overpaid: false });
  assert.deepEqual(await finishTryResult(fakeDb({ status: "paid" }), 1, 7, true, "SUCCESS", "api"),
    { status: "paid", overpaid: false }, "missing overpaid defaults to false");
  assert.equal(await finishTry(fakeDb({ status: "paid", overpaid: true }), 1, 7, true, "SUCCESS", "api"), "paid");
});
