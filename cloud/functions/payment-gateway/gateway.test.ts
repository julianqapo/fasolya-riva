// cloud/functions/payment-gateway/gateway.test.ts — the payment-gateway cloud function's rules (gateway.ts): only a ZainCash
// save or test is read, with a well-formed client id and secret; the live server only once it is known; what ZainCash's
// answer to a login means, against a stand-in for ZainCash (its server holds no business's data), and, where this machine
// reaches it, against ZainCash's real test server with the logins its documentation publishes (skipped elsewhere: TESTS RUN
// ON ANY MACHINE).
import { test } from "node:test";
import assert from "node:assert/strict";
import { dbCode, last4, paidOf, readAsk, vaultName, ZAINCASH_TEST_URL, zaincashBase, zaincashCheck, zaincashStart, zaincashStatus } from "./gateway.ts";

test("only a ZainCash save or test is read, strictly", () => {
  assert.deepEqual(readAsk({ action: "save", provider: "zaincash", testMode: true, clientId: " 758055f4a8044779 ", secret: "bibLCGTxVAig5To3" }),
    { action: "save", provider: "zaincash", testMode: true, clientId: "758055f4a8044779", secret: "bibLCGTxVAig5To3" });
  assert.deepEqual(readAsk({ action: "save", provider: "zaincash", testMode: false, clientId: "758055f4a8044779" }),
    { action: "save", provider: "zaincash", testMode: false, clientId: "758055f4a8044779", secret: null }, "no secret: keep the saved one");
  assert.deepEqual(readAsk({ action: "test", provider: "zaincash" }), { action: "test", provider: "zaincash" });
  for (const bad of [null, [], "save", {}, { action: "save", provider: "qicard", testMode: true, clientId: "758055f4a8044779" },
    { action: "save", provider: "zaincash", testMode: "yes", clientId: "758055f4a8044779" },
    { action: "save", provider: "zaincash", testMode: true, clientId: "short" },
    { action: "save", provider: "zaincash", testMode: true, clientId: "7580 55f4a8044779" },
    { action: "save", provider: "zaincash", testMode: true, clientId: "758055f4a8044779", secret: "has a space" },
    { action: "save", provider: "zaincash", testMode: true, clientId: "758055f4a8044779", secret: "1234567" },
    { action: "save", provider: "zaincash", testMode: true, clientId: "758055f4a8044779", secret: 12345678 },
    { action: "save", provider: "zaincash", testMode: true, clientId: "758055f4a8044779", secret: "x".repeat(201) },
    { action: "delete", provider: "zaincash" }]) assert.equal(readAsk(bad), null, JSON.stringify(bad));
});

test("a customer's Pay online and its confirmation are read strictly (0296)", () => {
  const key = "4d7cf471-9255-4915-a73a-f48bda04290d";
  assert.deepEqual(readAsk({ action: "start", idBusiness: 1, choice: "mine", requestKey: key, language: "syr" }),
    { action: "start", idBusiness: 1, choice: "mine", amount: null, requestKey: key, language: "ar" }, "Syriac readers get ZainCash's Arabic page");
  assert.deepEqual(readAsk({ action: "start", idBusiness: 1, choice: "custom", amount: 5000, requestKey: key, language: "ku" }),
    { action: "start", idBusiness: 1, choice: "custom", amount: 5000, requestKey: key, language: "ku" });
  assert.deepEqual(readAsk({ action: "start", idBusiness: 1, choice: "full", amount: 999, requestKey: key }),
    { action: "start", idBusiness: 1, choice: "full", amount: null, requestKey: key, language: "en" }, "an amount counts only for custom");
  assert.deepEqual(readAsk({ action: "confirm", idBusiness: 1, id: 7 }), { action: "confirm", idBusiness: 1, id: 7 });
  for (const bad of [{ action: "start", idBusiness: 1, choice: "custom", requestKey: key }, { action: "start", idBusiness: 1, choice: "custom", amount: 10.5, requestKey: key },
    { action: "start", idBusiness: 1, choice: "custom", amount: -5, requestKey: key }, { action: "start", idBusiness: 1, choice: "all", requestKey: key },
    { action: "start", idBusiness: "1", choice: "full", requestKey: key }, { action: "start", idBusiness: 1, choice: "full", requestKey: "x" },
    { action: "confirm", idBusiness: 1 }, { action: "confirm", idBusiness: 0, id: 1 }]) assert.equal(readAsk(bad), null, JSON.stringify(bad));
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

// ZainCash's own test server, with the test merchant its documentation publishes (docs.zaincash.iq): the real door accepts
// them and refuses a wrong secret. Skipped where this machine cannot reach it.
test("ZainCash's real test server accepts its published test logins and refuses a wrong secret", async (t) => {
  const reach = await fetch(`${ZAINCASH_TEST_URL}/oauth2/token`, { method: "POST", signal: AbortSignal.timeout(8000) }).then(() => true, () => false);
  if (!reach) { t.skip("ZainCash's test server cannot be reached from here"); return; }
  assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "758055f4a8044779a35f6ceb69f858b3", "bibLCGTxVAig5To3OLLKPJQMlRR7Pefp"), "ok");
  assert.equal(await zaincashCheck(ZAINCASH_TEST_URL, "758055f4a8044779a35f6ceb69f858b3", "wrongSecretValue123"), "refused");
});

// What ZainCash's test server answers when a payment starts and when it is asked about one (its documentation shows no
// sample): printed so the shapes the customer's "Pay online" reads are the real ones. Skipped where it cannot be reached.
test("ZainCash's test server: a payment started and asked about (its answers printed)", async (t) => {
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
