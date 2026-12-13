// cloud/functions/payment-gateway/gateway.ts — the rules of the payment-gateway cloud function (ONLINE PAYMENT GATEWAY
// RULE), on their own so they are tested without the cloud (gateway.test.ts): what the owner's request may hold, where
// ZainCash is reached, and what ZainCash's answer to a login means. Only ZainCash for now; Qi Card comes once its test
// logins are given (pending-issues.md: Online payments, the customer side).
//
// ZainCash (docs.zaincash.iq): a business's logins are a client id and a client secret. The check asks ZainCash for a
// login (POST /oauth2/token, client_credentials, the scopes a payment needs); an access token back means the logins work.

export type SaveAsk = { action: "save"; provider: "zaincash"; testMode: boolean; clientId: string; secret: string | null };
export type TestAsk = { action: "test"; provider: "zaincash" };
export type Ask = SaveAsk | TestAsk;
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

/** Asks ZainCash for a login with these logins: "ok" (a token came back), "refused" (ZainCash said no to the logins), or
 *  "unreachable" (no answer in 10 seconds, or one that says nothing about the logins: tried again later, never saved as
 *  failed). */
export async function zaincashCheck(base: string, clientId: string, secret: string, fetcher: typeof fetch = fetch): Promise<Check> {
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
  return typeof body?.access_token === "string" && body.access_token.length > 0 ? "ok" : "unreachable";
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
