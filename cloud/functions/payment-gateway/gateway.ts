// cloud/functions/payment-gateway/gateway.ts — the rules of the payment-gateway cloud function (ONLINE PAYMENT GATEWAY
// RULE), on their own so they are tested without the cloud (gateway.test.ts): what the owner's request may hold, where each
// provider is reached, and what its answers mean. Three providers, one shape (Provider, below):
//   ZainCash (docs.zaincash.iq): a client id and a client secret; a login (POST /oauth2/token) proves them; public test server.
//   FastPay (fast-pay.iq; owner, 2026-12-13): a store id and a store password, sent in every call; payment/initiation and
//     payment/validate. Its staging server takes only stores FastPay gives out, so no public test logins.
//   Qi Card (developers-gate.qi.iq; owner, 2026-12-13): a terminal id, a username and a password (Basic login and the
//     X-Terminal-Id header); POST /payment and GET /payment/<id>/status; a public sandbox with its own test logins.
export type ProviderName = "zaincash" | "fastpay" | "qicard";
/** What is not secret, per provider: the keys the database checks (fn_payment_gateway_settings_ok). */
export type Settings = Record<string, string>;
export type SaveAsk = { action: "save"; provider: ProviderName; testMode: boolean; settings: Settings; secret: string | null };
export type TestAsk = { action: "test"; provider: ProviderName };
/** A customer's "Pay online" (0296): the place, the choice, the amount only for "custom", the tap's key and the language of
 *  the provider's page. */
export type StartAsk = { action: "start"; idBusiness: number; choice: "full" | "mine" | "custom"; amount: number | null; requestKey: string;
  language: "en" | "ar" | "ku"; provider: ProviderName };
/** A customer pays a debt a place put on their account online (0319, ONLINE PAYMENT GATEWAY RULE point 12): the place, the
 *  debt (list_my_debts' id), the amount (null: all of it), the tap's key, the language of the provider's page. */
export type StartDebtAsk = { action: "start_debt"; idBusiness: number; idDebt: number; amount: number | null; requestKey: string;
  language: "en" | "ar" | "ku"; provider: ProviderName };
/** Back from the provider's page: which try to confirm. */
export type ConfirmAsk = { action: "confirm"; idBusiness: number; id: number };
export type Ask = SaveAsk | TestAsk | StartAsk | StartDebtAsk | ConfirmAsk;
export type Check = "ok" | "refused" | "unreachable";

/** The page a customer is sent to must be the provider's own: its domain or one under it, never a look-alike
 *  ("payzaincash.iq", "taxi.iq"). */
export const PAGE: Record<ProviderName, RegExp> = {
  zaincash: /^https:\/\/([a-z0-9-]+\.)*zaincash\.iq\//,
  fastpay: /^https:\/\/([a-z0-9-]+\.)*fast-pay\.iq\//,
  qicard: /^https:\/\/([a-z0-9-]+\.)*qi\.iq\//,
};

/** The development project (scripts/release: DEV_REF), the one place test payments are taken besides this computer. */
export const DEV_PROJECT = "ujnhhywkyiucczmmgtto";
/** Whether this project takes test payments (a provider's test server, no real money): the development project and this
 *  computer's test databases only, never production (owner, 2026-12-13), told by the project's own address (SUPABASE_URL).
 *  Why the address: hosted Supabase refuses a database setting, and both projects run the same migrations, so the database
 *  cannot tell them apart. Example: on production a Qi Card account left on the test server would let Omar pay table 4's
 *  40,000 IQD with Qi Card's published test card; the bill closed and Riva received nothing. shared/services/settings.ts has
 *  the same rule for the Settings page, which shows the Test or Live choice only here. */
export function testPaymentsAllowed(projectUrl: string | undefined): boolean {
  let host: string;
  try { host = new URL(projectUrl ?? "").hostname; } catch { return false; }
  return host === `${DEV_PROJECT}.supabase.co` || host === "localhost" || host === "127.0.0.1" || host === "[::1]";
}

/** ZainCash's test server, public in its documentation (no real money). The live one is given at the contract. */
export const ZAINCASH_TEST_URL = "https://pg-api-uat.zaincash.iq";
/** What a payment needs from ZainCash: start one, and read its status. */
export const ZAINCASH_SCOPE = "payment:read payment:write";

/** The same shapes the database checks (fn_payment_gateway_settings_ok), so a wrong id never reaches a provider. */
const SETTINGS: Record<ProviderName, Record<string, RegExp>> = {
  zaincash: { client_id: /^[A-Za-z0-9._-]{8,100}$/ },
  fastpay: { store_id: /^[A-Za-z0-9._-]{3,64}$/ },
  // plain English letters, digits and signs only (0315): a header and a Basic login carry nothing else, so an Arabic digit was
  // never sent and the owner read "the provider did not answer" forever
  qicard: { terminal_id: /^[\x20-\x7e]{1,100}$/, username: /^[\x20-\x7e]{1,100}$/ },
};
const PROVIDERS = Object.keys(SETTINGS) as ProviderName[];
const isProvider = (v: unknown): v is ProviderName => typeof v === "string" && (PROVIDERS as string[]).includes(v);
/** A secret: 8 to 200 visible characters, no space (a space is a copy mistake). */
const SECRET = /^[\x21-\x7e]{8,200}$/;

/** The request, read strictly; null for anything else. A save without a secret keeps the saved one (only the client id or
 *  test/live changed). */
export function readAsk(body: unknown): Ask | null {
  const b = (body && typeof body === "object" && !Array.isArray(body) ? body : {}) as Record<string, unknown>;
  const id = (v: unknown) => (typeof v === "number" && Number.isSafeInteger(v) && v > 0 ? v : null);
  if (b.action === "start") {
    const idBusiness = id(b.idBusiness);
    if (!idBusiness || (b.choice !== "full" && b.choice !== "mine" && b.choice !== "custom")) return null;
    if (typeof b.requestKey !== "string" || !UUID.test(b.requestKey)) return null;
    let amount: number | null = null;
    if (b.choice === "custom") { amount = id(b.amount); if (!amount) return null; }
    const language = b.language === "ar" || b.language === "syr" ? "ar" : b.language === "ku" ? "ku" : "en";   // no provider's page has Syriac
    if (!isProvider(b.provider)) return null;
    return { action: "start", idBusiness, choice: b.choice, amount, requestKey: b.requestKey, language, provider: b.provider };
  }
  if (b.action === "start_debt") {
    const idBusiness = id(b.idBusiness), idDebt = id(b.idDebt);
    if (!idBusiness || !idDebt || typeof b.requestKey !== "string" || !UUID.test(b.requestKey)) return null;
    const amount = b.amount === null || b.amount === undefined ? null : id(b.amount);
    if (b.amount !== null && b.amount !== undefined && !amount) return null;
    const language = b.language === "ar" || b.language === "syr" ? "ar" : b.language === "ku" ? "ku" : "en";
    if (!isProvider(b.provider)) return null;
    return { action: "start_debt", idBusiness, idDebt, amount, requestKey: b.requestKey, language, provider: b.provider };
  }
  if (b.action === "confirm") {
    const idBusiness = id(b.idBusiness), pay = id(b.id);
    return idBusiness && pay ? { action: "confirm", idBusiness, id: pay } : null;
  }
  if (!isProvider(b.provider)) return null;
  const provider = b.provider;
  if (b.action === "test") return { action: "test", provider };
  if (b.action !== "save" || typeof b.testMode !== "boolean") return null;
  // the settings: exactly this provider's keys
  const given = (b.settings && typeof b.settings === "object" && !Array.isArray(b.settings) ? b.settings : null) as Record<string, unknown> | null;
  if (!given) return null;
  const want = SETTINGS[provider];
  if (Object.keys(given).sort().join() !== Object.keys(want).sort().join()) return null;
  const settings: Settings = {};
  for (const [k, re] of Object.entries(want)) {
    const v = typeof given[k] === "string" ? (given[k] as string).trim() : null;
    if (v === null || !re.test(v)) return null;
    settings[k] = v;
  }
  let secret: string | null = null;
  if (b.secret !== undefined && b.secret !== null && b.secret !== "") {
    if (typeof b.secret !== "string" || !SECRET.test(b.secret.trim())) return null;
    secret = b.secret.trim();
  }
  return { action: "save", provider, testMode: b.testMode, settings, secret };
}

/** Where ZainCash is reached: its test server, or the live one set on the function (ZAINCASH_LIVE_URL, an https address);
 *  null while the live one is not known yet. */
export function zaincashBase(testMode: boolean, liveUrl: string | undefined): string | null {
  if (testMode) return ZAINCASH_TEST_URL;
  const live = (liveUrl ?? "").trim().replace(/\/+$/, "");
  return /^https:\/\/[a-z0-9.-]+\.[a-z]{2,}$/i.test(live) ? live : null;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** A ZainCash login for these logins: the access token, "refused", or "unreachable" (as zaincashCheck). */
export async function zaincashToken(base: string, clientId: string, secret: string, fetcher: typeof fetch = fetch): Promise<{ token: string } | "refused" | "unreachable"> {
  let res: Response;
  try {
    res = await fetcher(`${base}/oauth2/token`, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded", Accept: "application/json" },
      body: new URLSearchParams({ grant_type: "client_credentials", client_id: clientId, client_secret: secret, scope: ZAINCASH_SCOPE }),
      signal: AbortSignal.timeout(10_000),
    });
  } catch {
    return "unreachable";
  }
  if (res.status === 400 || res.status === 401 || res.status === 403) return "refused";
  if (!res.ok) return "unreachable";
  const body = await res.json().catch(() => null) as { access_token?: unknown } | null;
  return typeof body?.access_token === "string" && body.access_token.length > 0 ? { token: body.access_token } : "unreachable";
}

/** Starts a ZainCash payment (POST /api/v2/payment-gateway/transaction/init) and gives ZainCash's id for it and the page the
 *  customer pays on; null when ZainCash did not start it. Its answer, as the test server gave it (2026-12-13):
 *  {"status":"SUCCESS","transactionDetails":{"transactionId":…},"redirectUrl":"https://pg-uat.zaincash.iq/transaction/pay?…"}. */
export async function zaincashStart(base: string, token: string, p: { orderId: string; amount: number; language: string; successUrl: string;
  failureUrl: string }, fetcher: typeof fetch = fetch): Promise<{ transactionId: string; redirectUrl: string } | null> {
  try {
    const res = await fetcher(`${base}/api/v2/payment-gateway/transaction/init`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify({ language: p.language, externalReferenceId: crypto.randomUUID(), orderId: p.orderId, serviceType: "Fasolya",
        amount: { value: p.amount, currency: "IQD" }, redirectUrls: { successUrl: p.successUrl, failureUrl: p.failureUrl } }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) return null;
    const b = await res.json() as { transactionDetails?: { transactionId?: unknown }; redirectUrl?: unknown };
    const transactionId = b.transactionDetails?.transactionId, redirectUrl = b.redirectUrl;
    return typeof transactionId === "string" && transactionId && typeof redirectUrl === "string" && PAGE.zaincash.test(redirectUrl)
      ? { transactionId, redirectUrl } : null;
  } catch {
    return null;
  }
}

/** Whether a refusal is about the account or the provider itself, not about one payment: no answer worth reading (5xx), too
 *  many questions (429), or logins it no longer takes (401, 403). A status check then answers null, and the payment sweep asks
 *  that account nothing more this run. Any other refusal is about the one payment asked (not found, an id it cannot read): it
 *  answers "pending", so only that payment is left waiting (0316). Why: Qi Card answers a payment it does not know with 403
 *  (code 12), and that one try, first in every run, stopped the sweep for the whole account. Example: Qi Card does not know try
 *  901; tries 880 and 885, paid by customers who lost signal, were never asked, and the bill asked for their money again. */
export const aboutTheAccount = (status: number) => status >= 500 || status === 429 || status === 401 || status === 403;

export type PaymentStatus = { state: "paid" | "failed" | "pending"; status: string; amount?: number; currency?: string };

const numField = (v: unknown): number | undefined => {
  if (v === null || v === undefined) return undefined;
  if (typeof v === "number") return v;
  if (typeof v === "string") return v.trim() === "" ? undefined : Number(v);
  return Number.NaN;
};
const firstNum = (...vals: unknown[]): number | undefined => {
  for (const v of vals) {
    const n = numField(v);
    if (n !== undefined) return n;
  }
  return undefined;
};
const strField = (v: unknown): string | undefined => (typeof v === "string" && v.trim() !== "" ? v.trim() : undefined);
const firstStr = (...vals: unknown[]): string | undefined => {
  for (const v of vals) {
    const s = strField(v);
    if (s !== undefined) return s;
  }
  return undefined;
};
const withMoney = (base: PaymentStatus, amount: number | undefined, currency: string | undefined): PaymentStatus => ({
  ...base,
  ...(amount !== undefined ? { amount } : {}),
  ...(currency !== undefined ? { currency } : {}),
});

/** Verifies that a provider's "paid" status explicitly reports both the expected amount and expected currency (fails
 *  closed when either is missing, blank, non-finite or mismatched so an unverified reply never credits a bill or debt). */
export function paidMatches(s: PaymentStatus, expectedAmount: number, expectedCurrency = "IQD"): boolean {
  if (s.amount === undefined || !Number.isFinite(s.amount) || !Number.isFinite(expectedAmount) || expectedAmount <= 0
      || !(Math.abs(s.amount - expectedAmount) <= 1e-6)) return false;
  if (s.currency === undefined || s.currency.trim().toUpperCase() !== expectedCurrency.toUpperCase()) return false;
  return true;
}

/** What ZainCash says of a payment now (GET …/transaction/inquiry/<id>): "paid" (SUCCESS), "failed" (FAILED, EXPIRED, with
 *  the status as the reason), "pending" (anything else: still on its page; a transaction it does not know, which it answers
 *  200 "Incorrect transaction ID"; an id it cannot read, 400), or null when it did not answer (aboutTheAccount). */
export async function zaincashStatus(base: string, token: string, transactionId: string, fetcher: typeof fetch = fetch):
  Promise<PaymentStatus | null> {
  try {
    const res = await fetcher(`${base}/api/v2/payment-gateway/transaction/inquiry/${encodeURIComponent(transactionId)}`, {
      headers: { Authorization: `Bearer ${token}`, Accept: "application/json" }, signal: AbortSignal.timeout(10_000) });
    if (!res.ok) return aboutTheAccount(res.status) ? null : { state: "pending", status: `HTTP_${res.status}` };
    const b = await res.json() as { status?: unknown; amount?: unknown; currency?: unknown;
      transactionDetails?: { amount?: unknown; currency?: unknown } };
    const status = String(b.status ?? "");
    const amtObj = (b.amount && typeof b.amount === "object" ? b.amount : b.transactionDetails?.amount && typeof b.transactionDetails.amount === "object"
      ? b.transactionDetails.amount : null) as { value?: unknown; currency?: unknown } | null;
    const amount = firstNum(amtObj ? amtObj.value : undefined, b.amount && typeof b.amount === "object" ? undefined : b.amount,
      b.transactionDetails?.amount && typeof b.transactionDetails.amount === "object" ? undefined : b.transactionDetails?.amount);
    const currency = firstStr(amtObj?.currency, b.currency, b.transactionDetails?.currency);
    return withMoney({ state: paidOf(status), status }, amount, currency);
  } catch {
    return null;
  }
}
/** ZainCash's status as a try's state. */
export const paidOf = (status: string): "paid" | "failed" | "pending" =>
  status === "SUCCESS" ? "paid" : status === "FAILED" || status === "EXPIRED" ? "failed" : "pending";

/** Asks ZainCash for a login with these logins: "ok" (a token came back), "refused" (ZainCash said no to the logins), or
 *  "unreachable" (no answer in 10 seconds, or one that says nothing about the logins: tried again later, never saved as
 *  failed). */
export async function zaincashCheck(base: string, clientId: string, secret: string, fetcher: typeof fetch = fetch): Promise<Check> {
  const t = await zaincashToken(base, clientId, secret, fetcher);
  return typeof t === "string" ? t : "ok";
}

/** What the owner sees of a secret: its last 4 characters. */
export const last4 = (secret: string): string => secret.slice(-4);
/** The secret's name in the Vault: one per business and provider, so two saves at once cannot make two. */
export const vaultName = (idBusiness: number, provider: string): string => `payment_gateway/${idBusiness}/${provider}`;

/** The error code inside a database refusal (fn_raise's DETAIL), or null. */
export function dbCode(e: unknown): string | null {
  const detail = (e as { detail?: unknown })?.detail;
  if (typeof detail !== "string") return null;
  try { const code = (JSON.parse(detail) as { code?: unknown }).code; return typeof code === "string" ? code : null; } catch { return null; }
}

// ---------------------------------------------------------------- FastPay ----------------------------------------------------
/** FastPay's two servers (its documentation): staging for its test stores, and the live one. */
export const FASTPAY_TEST_URL = "https://staging-apigw-merchant.fast-pay.iq";
export const FASTPAY_LIVE_URL = "https://apigw-merchant.fast-pay.iq";
const FASTPAY = "/api/v1/public/pgw/payment";
/** FastPay's order id: 8 to 32 letters and digits, unique per store; ours is the business and the try. */
export const fastpayOrder = (idBusiness: number, id: number) => `fasolya${idBusiness}x${id}`.slice(0, 32);

async function fastpayCall(base: string, path: string, body: object, fetcher: typeof fetch):
  Promise<{ code: number; data: Record<string, unknown> } | null> {
  try {
    const res = await fetcher(`${base}${FASTPAY}/${path}`, { method: "POST", headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify(body), signal: AbortSignal.timeout(10_000) });
    const b = await res.json().catch(() => null) as { code?: unknown; data?: unknown } | null;
    const code = Number(b?.code ?? res.status);
    return Number.isFinite(code) ? { code, data: (b?.data && typeof b.data === "object" ? b.data : {}) as Record<string, unknown> } : null;
  } catch { return null; }
}

/** Asks FastPay about an order that cannot exist: it answers "not found" to a store it knows, and 422 to wrong logins. */
export async function fastpayCheck(base: string, storeId: string, password: string, fetcher: typeof fetch = fetch): Promise<Check> {
  const r = await fastpayCall(base, "validate", { store_id: storeId, store_password: password, order_id: "fasolyacheck0000" }, fetcher);
  if (!r) return "unreachable";
  if (r.code === 422 || r.code === 401 || r.code === 403) return "refused";
  return r.code === 200 || r.code === 404 ? "ok" : "unreachable";
}

/** Starts a FastPay payment; its reference is our own order id. The page must be FastPay's own. Returns "refused" when
 *  FastPay rejected the merchant credentials so the caller shows PAYMENTS_UNAVAILABLE instead of GATEWAY_UNREACHABLE. */
export async function fastpayStart(base: string, storeId: string, password: string, p: { orderId: string; amount: number; successUrl: string;
  cancelUrl: string }, fetcher: typeof fetch = fetch): Promise<{ ref: string; redirectUrl: string } | "refused" | null> {
  const r = await fastpayCall(base, "initiation", { store_id: storeId, store_password: password, order_id: p.orderId, bill_amount: p.amount,
    currency: "IQD", cart: JSON.stringify([{ name: "Fasolya bill", qty: 1, unit_price: p.amount, sub_total: p.amount }]),
    success_url: p.successUrl, cancel_url: p.cancelUrl }, fetcher);
  if (!r) return null;
  if (r.code === 422 || r.code === 401 || r.code === 403) return "refused";
  const url = r.data.redirect_uri;
  return r.code === 200 && typeof url === "string" && PAGE.fastpay.test(url) ? { ref: p.orderId, redirectUrl: url } : null;
}

/** What FastPay says of an order now: Success is paid; Failed or Cancel(led) failed; "not found" or anything else still
 *  pending (the customer is on its page); null when it did not answer. */
export async function fastpayStatus(base: string, storeId: string, password: string, orderId: string, fetcher: typeof fetch = fetch):
  Promise<PaymentStatus | null> {
  const r = await fastpayCall(base, "validate", { store_id: storeId, store_password: password, order_id: orderId }, fetcher);
  if (!r) return null;
  if (r.code === 404) return { state: "pending", status: "NOT_FOUND" };
  if (r.code !== 200) return null;
  const status = String(r.data.status ?? "");
  // bill_amount is the gross amount the customer paid (matching initiation); received_amount may be net of FastPay's fee
  const amount = firstNum(r.data.bill_amount, r.data.received_amount, r.data.amount);
  const currency = firstStr(r.data.currency);
  return withMoney({ state: /^success$/i.test(status) ? "paid" : /^(failed|cancel|cancelled|canceled)$/i.test(status) ? "failed" : "pending", status },
    amount, currency);
}

// ---------------------------------------------------------------- Qi Card ----------------------------------------------------
/** Qi Card's public sandbox (developers-gate.qi.iq; its own test logins). The live address is given at the contract. */
export const QICARD_TEST_URL = "https://uat-sandbox-3ds-api.qi.iq/api/v1";
const qiHeaders = (terminalId: string, username: string, password: string) => ({ "X-Terminal-Id": terminalId,
  Authorization: `Basic ${btoa(`${username}:${password}`)}`, "Content-Type": "application/json", Accept: "application/json" });

/** Asks Qi Card about a payment that cannot exist. Its sandbox answers (measured 2026-12-13): right logins 403 with code 12
 *  ("payment not found": the logins worked), a wrong username or password 401 with code 27, a wrong terminal 403 with code 9;
 *  its documentation: 404 with code 4 for a payment not found. So only those two "not found" answers mean the logins work;
 *  401, code 27, or another 403 means refused; anything else is "unreachable": nothing is saved, and the owner tries again
 *  (owner, 2026-12-13). Why: any other answer read as working. Example: the live address set with a typo, Qi Card's server answers "page
 *  not found" (404, no code 4), Riva's account is saved as checked, and every customer's Qi Card payment then fails. */
export async function qicardCheck(base: string, terminalId: string, username: string, password: string, fetcher: typeof fetch = fetch): Promise<Check> {
  try {
    const res = await fetcher(`${base}/payment/${crypto.randomUUID()}/status`, { headers: qiHeaders(terminalId, username, password),
      signal: AbortSignal.timeout(10_000) });
    const b = await res.json().catch(() => null) as { error?: { code?: unknown } } | null;
    const code = Number(b?.error?.code);
    if ((res.status === 403 && code === 12) || (res.status === 404 && code === 4)) return "ok";
    if (res.status === 401 || code === 27 || res.status === 403) return "refused";
    return "unreachable";
  } catch { return "unreachable"; }
}

/** Starts a Qi Card payment: its paymentId and the page the customer pays on (Qi Card's own). Returns "refused" when
 *  Qi Card rejected the merchant credentials or terminal. */
export async function qicardStart(base: string, terminalId: string, username: string, password: string, p: { requestId: string; amount: number;
  language: string; finishUrl: string }, fetcher: typeof fetch = fetch): Promise<{ ref: string; redirectUrl: string } | "refused" | null> {
  try {
    const res = await fetcher(`${base}/payment`, { method: "POST", headers: qiHeaders(terminalId, username, password), signal: AbortSignal.timeout(10_000),
      body: JSON.stringify({ requestId: p.requestId, amount: p.amount, currency: "IQD", locale: p.language === "ar" ? "ar_IQ" : "en_US",
        finishPaymentUrl: p.finishUrl }) });
    if (!res.ok) {
      const b = await res.json().catch(() => null) as { error?: { code?: unknown } } | null;
      const errCode = Number(b?.error?.code);
      if (res.status === 401 || res.status === 403 || errCode === 27 || errCode === 9) return "refused";
      return null;
    }
    const b = await res.json() as { paymentId?: unknown; formUrl?: unknown };
    return typeof b.paymentId === "string" && b.paymentId && typeof b.formUrl === "string" && PAGE.qicard.test(b.formUrl)
      ? { ref: b.paymentId, redirectUrl: b.formUrl } : null;
  } catch { return null; }
}

/** What Qi Card says of a payment now: SUCCESS paid; FAILED, AUTHENTICATION_FAILED, EXPIRED or cancelled failed; CREATED and
 *  FORM_SHOWED (the customer is on its page) pending. EXPIRED is its sandbox's answer once the page ran out, not in its
 *  documentation (measured 2026-12-19); its page then says "Payment failed" and takes no card. Why: read as pending, the sweep
 *  asked about a dead payment for 24 hours and it never showed failed. A failed payment is never paid later on Qi Card's page:
 *  its Try Again sends the customer back to the app (measured 2026-12-19), whose next tap is a new try. A
 *  payment it does not know (its sandbox: 403 code 12; its documentation: 404 code 4) pending, as any other refusal about the
 *  one payment; null when it did not answer or refused the logins (aboutTheAccount). */
export async function qicardStatus(base: string, terminalId: string, username: string, password: string, paymentId: string, fetcher: typeof fetch = fetch):
  Promise<PaymentStatus | null> {
  try {
    const res = await fetcher(`${base}/payment/${encodeURIComponent(paymentId)}/status`, { headers: qiHeaders(terminalId, username, password),
      signal: AbortSignal.timeout(10_000) });
    if (!res.ok) {
      const code = Number((await res.json().catch(() => null) as { error?: { code?: unknown } } | null)?.error?.code);
      if ((res.status === 403 && code === 12) || (res.status === 404 && code === 4)) return { state: "pending", status: "NOT_FOUND" };
      return aboutTheAccount(res.status) ? null : { state: "pending", status: `HTTP_${res.status}` };
    }
    const b = await res.json() as { status?: unknown; canceled?: unknown; amount?: unknown; currency?: unknown };
    const status = String(b.status ?? "");
    const amount = numField(b.amount);
    const currency = strField(b.currency);
    if (b.canceled === true) return withMoney({ state: "failed", status: status && status !== "SUCCESS" ? status : "CANCELED" }, amount, currency);
    return withMoney({ state: status === "SUCCESS" ? "paid" : status === "FAILED" || status === "AUTHENTICATION_FAILED" || status === "EXPIRED" ? "failed" : "pending",
      status }, amount, currency);
  } catch { return null; }
}

// ---------------------------------------------------------------- one shape for the three ---------------------------------
/** A saved account as the function reads it from the Vault: its provider, settings, secret and server. */
export type Account = { provider: ProviderName; settings: Settings; secret: string; testMode: boolean };
/** Where each provider's live server is (ZainCash's and Qi Card's come at the contract, set on the function). */
export type LiveUrls = { zaincash?: string; qicard?: string };

const liveOf = (url: string | undefined) => {
  const live = (url ?? "").trim().replace(/\/+$/, "");
  return /^https:\/\/[a-z0-9.-]+\.[a-z]{2,}(\/[A-Za-z0-9/._-]*)?$/i.test(live) ? live : null;
};
/** The provider's server for this account, or null while its live one is not known. */
export function baseOf(a: Pick<Account, "provider" | "testMode">, live: LiveUrls): string | null {
  if (a.provider === "zaincash") return zaincashBase(a.testMode, live.zaincash);
  if (a.provider === "fastpay") return a.testMode ? FASTPAY_TEST_URL : FASTPAY_LIVE_URL;
  return a.testMode ? QICARD_TEST_URL : liveOf(live.qicard);
}

/** Checks an account's logins with its provider. */
export async function checkAccount(a: Account, base: string, fetcher: typeof fetch = fetch): Promise<Check> {
  if (a.provider === "zaincash") return zaincashCheck(base, a.settings.client_id, a.secret, fetcher);
  if (a.provider === "fastpay") return fastpayCheck(base, a.settings.store_id, a.secret, fetcher);
  return qicardCheck(base, a.settings.terminal_id, a.settings.username, a.secret, fetcher);
}

/** Starts a payment with the account's provider: its reference and the page to send the customer to; a string says why not. */
export async function startPayment(a: Account, base: string, p: { idBusiness: number; id: number; amount: number; language: string; backUrl: string },
  fetcher: typeof fetch = fetch): Promise<{ ref: string; redirectUrl: string } | string> {
  if (a.provider === "zaincash") {
    const t = await zaincashToken(base, a.settings.client_id, a.secret, fetcher);
    if (typeof t === "string") return t === "refused" ? "refused" : `ZainCash login ${t}`;
    const z = await zaincashStart(base, t.token, { orderId: `${p.idBusiness}-${p.id}`, amount: p.amount, language: p.language,
      successUrl: p.backUrl, failureUrl: p.backUrl }, fetcher);
    return z ? { ref: z.transactionId, redirectUrl: z.redirectUrl } : "ZainCash did not start the payment";
  }
  if (a.provider === "fastpay") {
    const f = await fastpayStart(base, a.settings.store_id, a.secret, { orderId: fastpayOrder(p.idBusiness, p.id), amount: p.amount,
      successUrl: p.backUrl, cancelUrl: p.backUrl }, fetcher);
    return f === "refused" ? "refused" : f ?? "FastPay did not start the payment";
  }
  const q = await qicardStart(base, a.settings.terminal_id, a.settings.username, a.secret, { requestId: crypto.randomUUID(), amount: p.amount,
    language: p.language, finishUrl: p.backUrl }, fetcher);
  return q === "refused" ? "refused" : q ?? "Qi Card did not start the payment";
}

/** What the provider says of a payment now. */
export async function paymentStatus(a: Account, base: string, ref: string, fetcher: typeof fetch = fetch):
  Promise<PaymentStatus | null> {
  if (a.provider === "zaincash") {
    const t = await zaincashToken(base, a.settings.client_id, a.secret, fetcher);
    return typeof t === "string" ? null : zaincashStatus(base, t.token, ref, fetcher);
  }
  if (a.provider === "fastpay") return fastpayStatus(base, a.settings.store_id, a.secret, ref, fetcher);
  return qicardStatus(base, a.settings.terminal_id, a.settings.username, a.secret, ref, fetcher);
}
