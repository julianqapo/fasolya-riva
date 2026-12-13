// cloud/functions/payment-gateway/gateway.ts — the rules of the payment-gateway cloud function (ONLINE PAYMENT GATEWAY
// RULE), on their own so they are tested without the cloud (gateway.test.ts): what the owner's request may hold, where
// ZainCash is reached, and what ZainCash's answer to a login means. Only ZainCash for now; Qi Card comes once its test
// sandbox is built in (pending-issues.md: Online payments: what is left after Pay online).
//
// ZainCash (docs.zaincash.iq): a business's logins are a client id and a client secret. The check asks ZainCash for a
// login (POST /oauth2/token, client_credentials, the scopes a payment needs); an access token back means the logins work.

export type SaveAsk = { action: "save"; provider: "zaincash"; testMode: boolean; clientId: string; secret: string | null };
export type TestAsk = { action: "test"; provider: "zaincash" };
/** A customer's "Pay online" (0296): the place, the choice, the amount only for "custom", the tap's key and the language of
 *  ZainCash's page. */
export type StartAsk = { action: "start"; idBusiness: number; choice: "full" | "mine" | "custom"; amount: number | null; requestKey: string;
  language: "en" | "ar" | "ku" };
/** Back from ZainCash's page: which try to confirm. */
export type ConfirmAsk = { action: "confirm"; idBusiness: number; id: number };
export type Ask = SaveAsk | TestAsk | StartAsk | ConfirmAsk;
export type Check = "ok" | "refused" | "unreachable";

/** ZainCash's test server, public in its documentation (no real money). The live one is given at the contract. */
export const ZAINCASH_TEST_URL = "https://pg-api-uat.zaincash.iq";
/** What a payment needs from ZainCash: start one, and read its status. */
export const ZAINCASH_SCOPE = "payment:read payment:write";

/** The same shape the database checks (fn_payment_gateway_settings_ok), so a wrong id never reaches ZainCash. */
const CLIENT_ID = /^[A-Za-z0-9._-]{8,100}$/;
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
    const language = b.language === "ar" || b.language === "syr" ? "ar" : b.language === "ku" ? "ku" : "en";   // ZainCash's page has no Syriac
    return { action: "start", idBusiness, choice: b.choice, amount, requestKey: b.requestKey, language };
  }
  if (b.action === "confirm") {
    const idBusiness = id(b.idBusiness), pay = id(b.id);
    return idBusiness && pay ? { action: "confirm", idBusiness, id: pay } : null;
  }
  if (b.provider !== "zaincash") return null;
  if (b.action === "test") return { action: "test", provider: "zaincash" };
  if (b.action !== "save" || typeof b.testMode !== "boolean" || typeof b.clientId !== "string") return null;
  const clientId = b.clientId.trim();
  if (!CLIENT_ID.test(clientId)) return null;
  let secret: string | null = null;
  if (b.secret !== undefined && b.secret !== null && b.secret !== "") {
    if (typeof b.secret !== "string" || !SECRET.test(b.secret.trim())) return null;
    secret = b.secret.trim();
  }
  return { action: "save", provider: "zaincash", testMode: b.testMode, clientId, secret };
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
    return typeof transactionId === "string" && transactionId && typeof redirectUrl === "string" && /^https:\/\/[a-z0-9.-]*zaincash\.iq\//.test(redirectUrl)
      ? { transactionId, redirectUrl } : null;
  } catch {
    return null;
  }
}

/** What ZainCash says of a payment now (GET …/transaction/inquiry/<id>): "paid" (SUCCESS), "failed" (FAILED, EXPIRED, with
 *  the status as the reason), "pending" (anything else: still on its page), or null when it did not answer. */
export async function zaincashStatus(base: string, token: string, transactionId: string, fetcher: typeof fetch = fetch):
  Promise<{ state: "paid" | "failed" | "pending"; status: string } | null> {
  try {
    const res = await fetcher(`${base}/api/v2/payment-gateway/transaction/inquiry/${encodeURIComponent(transactionId)}`, {
      headers: { Authorization: `Bearer ${token}`, Accept: "application/json" }, signal: AbortSignal.timeout(10_000) });
    if (!res.ok) return null;
    const status = String((await res.json() as { status?: unknown }).status ?? "");
    return { state: paidOf(status), status };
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
