// cloud/functions/payment-gateway/handler.ts — what the payment-gateway cloud function does with a request (ONLINE PAYMENT
// GATEWAY RULE): the one place that touches a business's payment secret, for ZainCash, FastPay and Qi Card alike (gateway.ts:
// one shape for the three). index.ts gives it the cloud's database and the project's settings; the tests give it the
// development copy of the cloud database (shared/services/supabase/dev-cloud.int.ts), so they send real requests to this code.
// The owner's Settings page sends a provider's logins here; it checks the owner
// with their own login (payment_gateway_owner: the owner's email login, at any time; never the POS login), asks the provider
// whether they work, and only if it accepts them puts the secret in the project's Vault and saves the account
// (save_payment_gateway, as the role fasolya_payments) in one transaction. "Test connection" checks the saved logins again
// and records the answer (record_payment_gateway_test); a refusal switches online payment off. The secret is never sent
// back: the owner sees only its last 4 characters.
//   {action: "save", provider, testMode, settings: {client_id} | {store_id} | {terminal_id, username}, secret?} → {ok: true, is_enabled}
//   {action: "test", provider}                                                                              → {test_passed, is_enabled}
// A seated customer's "Pay online" (0296), with the customer's own login:
//   {action: "start", idBusiness, choice: "full" | "mine" | "custom", amount?, requestKey, language, provider}
//       → {id, amount, redirect_url}: start_online_payment works out the amount; the try's own provider starts the payment; the
//         app sends the customer to redirect_url (the provider's page), which sends them back to <place>/table/?paid=<id>
//   {action: "start_debt", idBusiness, idDebt, amount?, requestKey, language, provider}
//       → the same, for a debt the place put on the customer's account (0319): start_debt_payment works out the amount (none:
//         all that is still owed) and the provider's page sends them back to /account?window=debts&place=<business>&paid=<id>
//   {action: "confirm", idBusiness, id} → {status, overpaid?}: never trusting the way back, it asks the provider about the try and records the
//         answer (finish_online_payment, as fasolya_payments): paid goes on the bill, or on the debt (overpaid: true when late)
// Test payments (a provider's test server) only where testPaymentsAllowed says (the development project, this computer): on
// production a test account is never saved, checked or used (TEST_PAYMENTS_OFF; a customer gets PAYMENTS_UNAVAILABLE).
import { allowedOrigin, readText } from "../customer-api/api.ts";
import { readAccount, readTryAccount, sameSettings } from "./account.ts";
import type { Db, Query } from "./db.ts";
import { finishTryResult, logAmountMismatch, logFailure } from "./finish.ts";
import { baseOf, checkAccount, dbCode, last4, paidMatches, paymentStatus, readAsk, startPayment, vaultName, type Account, type LiveUrls,
  type ProviderName } from "./gateway.ts";

const SITE = "https://go.fasolya.com";

/** The project the function runs on: its database, its address and public key, the live servers set on it (ZAINCASH_LIVE_URL,
 *  QICARD_LIVE_URL), and whether it takes test payments (testPaymentsAllowed). */
export type Project = { db: Db; url: string; anon: string; live: LiveUrls; testPayments: boolean };

type Owner = { id_business: number; id_staff: number; secret_id: string | null };

export function paymentGateway({ db, url, anon, live, testPayments }: Project): (req: Request) => Promise<Response> {
  // a business's account with one provider now, with its secret (account.ts; never sent anywhere but to that provider): for
  // the owner's Settings. A customer's try is started and asked about with the account it kept (readTryAccount, 0370)
  const account = (idBusiness: number, provider: ProviderName) => readAccount(db, idBusiness, provider);
  const tryAccount = async (idBusiness: number, id: number) => (await readTryAccount(db, idBusiness, id))?.account;
  /** The provider's server for an account, or null: none saved, its live server not known yet, or a test account where test
   *  payments are off (production). */
  const serverOf = (a: Account | undefined) => (a && (!a.testMode || testPayments) ? baseOf(a, live) : null);
  const asPayments = <T,>(run: (q: Query) => Promise<T>) => db.begin(async (q) => {
    await q("SET LOCAL ROLE fasolya_payments");
    return await run(q);
  });

  return async (req) => {
    const origin = allowedOrigin(req.headers.get("origin"));
    const cors: Record<string, string> = origin
      ? { "Access-Control-Allow-Origin": origin, "Access-Control-Allow-Headers": "content-type, apikey, authorization, x-client-info",
          "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }
      : {};
    const reply = (status: number, body: object) =>
      new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" } });

    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    if (req.method !== "POST") return reply(405, { code: "INVALID_VALUE" });
    if (Number(req.headers.get("content-length") ?? 0) > 4096) return reply(413, { code: "INVALID_VALUE" });
    const authorization = req.headers.get("authorization");
    if (!authorization) return reply(401, { code: "LOGIN_AGAIN" });
    // read only up to the limit: a request sent in pieces names no size (customer-api/api.ts: readText)
    const text = await readText(req.body, 4096).catch(() => "");
    if (text === null) return reply(413, { code: "INVALID_VALUE" });
    let body: unknown = null;
    try { body = JSON.parse(text); } catch { /* not JSON: refused just below */ }
    const ask = readAsk(body);
    if (!ask) return reply(400, { code: "INVALID_VALUE" });

    // the caller's own login, passed on: the database checks who it is, as on a direct call; its refusal's code is passed back
    const asCaller = async <T,>(fn: string, args: object): Promise<{ ok: true; body: T } | { ok: false; status: number; code: string }> => {
      const r = await fetch(`${url}/rest/v1/rpc/${fn}`, { method: "POST", signal: AbortSignal.timeout(10_000),
        headers: { apikey: anon, authorization, "content-type": "application/json" }, body: JSON.stringify(args) });
      if (r.ok) return { ok: true, body: await r.json() as T };
      let body: { details?: string; code?: string } | null = null;
      try { body = await r.json() as { details?: string; code?: string }; } catch { /* not JSON */ }
      let code: string | null = null;
      try { code = (JSON.parse(body?.details ?? "{}") as { code?: string }).code ?? null; } catch { /* not JSON */ }
      if (!code) {
        if (r.status === 401 || body?.code === "PGRST301" || body?.code === "PGRST303") code = "LOGIN_AGAIN";
        else if (body?.code === "57014" || r.status === 504) code = "TIMEOUT";
        else if (r.status >= 500) code = "UNKNOWN";
        else if (r.status === 403) code = "NO_PERMISSION";
        else code = "UNKNOWN";
      }
      return { ok: false, status: r.status === 401 ? 401 : r.status === 403 ? 403 : r.status >= 500 ? 502 : 400, code };
    };

    if (ask.action === "start" || ask.action === "start_debt" || ask.action === "confirm") {
      try {
        if (ask.action === "start" || ask.action === "start_debt") {
          const started = ask.action === "start"
            ? await asCaller<{ id: number; amount: string | number; slug: string }>("start_online_payment",
              { p_request_key: ask.requestKey, p_id_business: ask.idBusiness, p_choice: ask.choice, p_amount: ask.amount, p_provider: ask.provider })
            : await asCaller<{ id: number; amount: string | number; slug: string }>("start_debt_payment",
              { p_request_key: ask.requestKey, p_id_business: ask.idBusiness, p_id_debt: ask.idDebt, p_amount: ask.amount, p_provider: ask.provider });
          if (!started.ok) return reply(started.status, { code: started.code });
          const { id, slug } = started.body, amount = Number(started.body.amount);
          // the try as saved: a "Try again" gives back the first tap's try, and it is started (and later asked about) with the
          // account it was saved with, never the provider this request names (0314 also refuses another one), nor an account
          // the owner saved since (0370)
          const tryNow = async () => (await db.query(`SELECT p.provider_ref, p.status FROM public.customer_online_payment p
             WHERE p.id_business = $1 AND p.id = $2`, [ask.idBusiness, id]))[0];
          // the customer's own earlier tap, not someone else at the table: it ended (a new tap starts a new try), or it already
          // reached the provider's page, which cannot be given twice (the customer waits for it)
          const taken = (r: Record<string, unknown> | undefined) =>
            r?.status === "failed" || r?.status === "cancelled" ? "PAYMENT_TRY_FAILED"
              : !r || r.provider_ref || r.status !== "pending" ? "PAYMENT_STARTED" : null;
          const row = await tryNow();
          const before = taken(row);
          if (before) return reply(409, { code: before });
          // only the provider's answer ends a try (owner, 2026-12-15): a failure of ours below changes nothing on it. A try
          // with no page stops holding its bill after a minute by itself (fn_online_payment_holds), and the next minute
          // wake_payment_sweep marks it failed, since it can never get a page (0345), so its Try again stops above. Why:
          // a "Try again" runs beside the first tap on the same try; its failed call to the provider marked failed the try
          // the first tap had just given a page, and the customer's real payment never reached the bill
          const acc = await tryAccount(ask.idBusiness, id);
          const base = serverOf(acc);
          if (!acc || !base) return reply(503, { code: "PAYMENTS_UNAVAILABLE" });
          const back = ask.action === "start" ? `${origin ?? SITE}/${slug}/table/?paid=${id}`
            : `${origin ?? SITE}/account?window=debts&place=${ask.idBusiness}&paid=${id}`;
          // no address for the provider's own "paid" notice (owner, 2026-12-13): this function answers only logins, so Qi Card's
          // notice was refused every time; the customer's way back and the payment sweep ask the provider themselves
          const z = await startPayment(acc, base, { idBusiness: ask.idBusiness, id, amount, language: ask.language, backUrl: back });
          // the provider gave no page: first the try as it is now, since the same tap's other request may have saved its page
          // while this one waited (FastPay's and ZainCash's order number is the try's own, the same for both requests, so the
          // second may be refused). Why: Sara read "FastPay didn't answer" while her payment page was already open, and her
          // next tap said it was already started
          if (typeof z === "string") {
            const after = taken(await tryNow());
            if (after) return reply(409, { code: after });
            return reply(z === "refused" ? 503 : 502, { code: z === "refused" ? "PAYMENTS_UNAVAILABLE" : "GATEWAY_UNREACHABLE" });
          }
          // a try over a minute old without its page no longer holds the bill (0317): someone else at the table may be paying
          // the same money, so it gets no page, and the customer's next tap is a new try
          try {
            await asPayments((q) => q("SELECT public.set_online_payment_ref($1, $2, $3)", [ask.idBusiness, id, z.ref]));
          } catch (e) {
            if (dbCode(e) === "PAYMENT_TRY_FAILED") return reply(409, { code: "PAYMENT_TRY_FAILED" });
            // the same tap's other request ("Try again" while this one waited on the provider) saved its page first, or the
            // try ended meanwhile: answered from the try as it is now, as above, never as a failure of ours. Why: it was logged
            // as critical and the customer read an unclear error, while their payment page was already open. The page the
            // provider made for this request is never shown, so nobody can pay on it
            const after = dbCode(e) === "INVALID_VALUE" ? taken(await tryNow()) : null;
            if (after) return reply(409, { code: after });
            throw e;
          }
          return reply(200, { id, amount, redirect_url: z.redirectUrl });
        }
        const mine = await asCaller<{ status: string; provider_ref: string | null; provider: ProviderName | null; overpaid?: boolean }>("my_online_payment",
          { p_id_business: ask.idBusiness, p_id: ask.id });
        if (!mine.ok) return reply(mine.status, { code: mine.code });
        if (mine.body.status !== "pending" || !mine.body.provider_ref) {
          return reply(200, { status: mine.body.status, ...(mine.body.overpaid ? { overpaid: true } : {}) });
        }
        // the account the try is paid into, never the one saved now (0370)
        const tried = await readTryAccount(db, ask.idBusiness, ask.id);
        const acc = tried?.account;
        const base = serverOf(acc);
        if (!tried || !acc || !base) return reply(503, { code: "PAYMENTS_UNAVAILABLE" });
        const z = await paymentStatus(acc, base, mine.body.provider_ref);
        if (!z) return reply(502, { code: "GATEWAY_UNREACHABLE" });
        if (z.state === "pending") return reply(200, { status: "pending" });
        // verify any amount / currency returned by the provider matches what we started before crediting the bill
        if (z.state === "paid" && !paidMatches(z, tried.amount)) {
          await logAmountMismatch(db, { idBusiness: ask.idBusiness, id: ask.id, source: "api", fn: "payment-gateway",
            provider: acc.provider, ref: mine.body.provider_ref, expectedAmount: tried.amount, gotAmount: z.amount, gotCurrency: z.currency });
          return reply(200, { status: "pending" });
        }
        // not recorded (a database error, logged): the try stays waiting and the sweep records it within a minute (0303)
        const done = await finishTryResult(db, ask.idBusiness, ask.id, z.state === "paid", z.status, "api");
        return reply(200, done ? { status: done.status, ...(done.overpaid ? { overpaid: true } : {}) } : { status: "pending" });
      } catch (e) {
        const code = dbCode(e);
        await logFailure(db, { idBusiness: ask.idBusiness, source: "api", code, error: e,
          details: { function: "payment-gateway", action: ask.action }, severity: "critical",
          ...(ask.action === "confirm" ? { table: "customer_online_payment", id: ask.id } : {}) });
        return code ? reply(400, { code }) : reply(500, { code: "PAYMENTS_UNAVAILABLE" });
      }
    }

    let idBusiness = 0;   // known once the owner is
    try {
      // the caller's own login, checked by the database: only the business's owner, with their email login (0310: at any time)
      const who = await asCaller<Owner>("payment_gateway_owner", { p_provider: ask.provider });
      if (!who.ok) return reply(who.status, { code: who.code });
      const owner = who.body;
      idBusiness = owner.id_business;

      const saved = owner.secret_id ? await account(owner.id_business, ask.provider) : undefined;

      if (ask.action === "test") {
        if (!saved) return reply(404, { code: "NOT_FOUND" });
        if (saved.testMode && !testPayments) return reply(400, { code: "TEST_PAYMENTS_OFF" });
        const base = baseOf(saved, live);
        if (!base) return reply(503, { code: "GATEWAY_LIVE_UNAVAILABLE" });
        const check = await checkAccount(saved, base);
        if (check === "unreachable") return reply(502, { code: "GATEWAY_UNREACHABLE" });
        const [row] = await asPayments((q) => q("SELECT public.record_payment_gateway_test($1, $2, $3) AS r", [owner.id_business, ask.provider, check === "ok"]));
        return reply(200, row.r as object);
      }

      // production takes no test payments: an account on a provider's test server is never saved there
      if (ask.testMode && !testPayments) return reply(400, { code: "TEST_PAYMENTS_OFF" });
      const secret = ask.secret ?? saved?.secret ?? null;
      if (!secret) return reply(400, { code: "SECRET_REQUIRED" });
      const trying: Account = { provider: ask.provider, settings: ask.settings, secret, testMode: ask.testMode };
      const base = baseOf(trying, live);
      if (!base) return reply(503, { code: "GATEWAY_LIVE_UNAVAILABLE" });
      const check = await checkAccount(trying, base);
      if (check === "refused") return reply(422, { code: "GATEWAY_REFUSED" });
      if (check === "unreachable") return reply(502, { code: "GATEWAY_UNREACHABLE" });

      // another account (other settings, or test and live), not a new secret for the same one: it gets a Vault secret of its own
      // (the table refuses otherwise, trg_payment_gateway_own_secret), and the old one is kept, renamed, for the customers' tries
      // paid into the old account, which are asked about with it (0370). Why: a later new password for the new account would
      // be written over a shared secret. Example: Sara's 30,000 paid at 20:25 into store "riva-old" is still asked at riva-old
      // with riva-old's password after Riva saves "riva-new"
      const another = !!owner.secret_id && (!saved || saved.testMode !== ask.testMode || !sameSettings(saved.settings, ask.settings));
      // the provider accepted them: the secret into the Vault and the account saved, in one transaction (both, or neither)
      const save = () => db.begin(async (q) => {
        let secretId = owner.secret_id;
        if (another) {
          // the secret named for this account now (the old one, or one a save at the same moment just made) is renamed, so
          // the new one can take the name; its account's tries still find it by its id
          const name = vaultName(owner.id_business, ask.provider);
          const [held] = await q("SELECT id FROM vault.secrets WHERE name = $1", [name]);
          if (held) await q("SELECT vault.update_secret($1::uuid, new_name => $2)", [held.id, `${name}/until/${new Date().toISOString()}`]);
          secretId = (await q("SELECT vault.create_secret($1, $2, 'Fasolya: a business''s payment secret') AS id", [secret, name]))[0].id as string;
        } else if (ask.secret && secretId) {
          await q("SELECT vault.update_secret($1::uuid, $2)", [secretId, ask.secret]);
        } else if (ask.secret) {
          const name = vaultName(owner.id_business, ask.provider);
          const [old] = await q("SELECT id FROM vault.secrets WHERE name = $1", [name]);   // left by a save whose row was refused
          if (old) { secretId = old.id as string; await q("SELECT vault.update_secret($1::uuid, $2)", [secretId, ask.secret]); }
          else secretId = (await q("SELECT vault.create_secret($1, $2, 'Fasolya: a business''s payment secret') AS id", [ask.secret, name]))[0].id as string;
        }
        await q("SET LOCAL ROLE fasolya_payments");
        const [row] = await q("SELECT public.save_payment_gateway($1, $2, $3, $4::jsonb, $5, $6::uuid, $7) AS r",
          [owner.id_business, owner.id_staff, ask.provider, JSON.stringify(ask.settings), ask.testMode, secretId, last4(secret)]);
        return row.r as { is_enabled: boolean };
      });
      let done: { is_enabled: boolean };
      try { done = await save(); } catch (e) {
        // two saves at the same moment both made the Vault secret: the second finds it the next time
        if ((e as { code?: string }).code !== "23505") throw e;
        done = await save();
      }
      return reply(200, { ok: true, is_enabled: done.is_enabled });
    } catch (e) {
      const code = dbCode(e);
      await logFailure(db, { idBusiness, source: "api", code, error: e,
        details: { function: "payment-gateway", action: ask.action, provider: ask.provider }, severity: "warning" });
      if (code) return reply(code === "NO_PERMISSION" ? 403 : 400, { code });
      return reply(500, { code: "PAYMENTS_UNAVAILABLE" });
    }
  };
}
