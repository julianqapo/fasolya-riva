// cloud/functions/payment-gateway/index.ts — the payment-gateway cloud function (ONLINE PAYMENT GATEWAY RULE): the one place
// that touches a business's payment secret. The owner's Settings page sends the ZainCash logins here; it checks the owner
// with their own login (payment_gateway_owner: the owner, with an email login made in the last 10 minutes), asks ZainCash
// for a login with them, and only if ZainCash gives one puts the secret in the project's Vault and saves the account
// (save_payment_gateway, as the role fasolya_payments) in one transaction. "Test connection" checks the saved logins again
// and records the answer (record_payment_gateway_test); a refusal switches online payment off. The secret is never sent
// back: the owner sees only its last 4 characters. Deployed with JWT checking on.
//   {action: "save", provider: "zaincash", testMode, clientId, secret?}  → {ok: true, is_enabled}
//   {action: "test", provider: "zaincash"}                               → {test_passed, is_enabled}
// Secret: ZAINCASH_LIVE_URL (the live server, given by ZainCash at the contract; without it only the test server works).
import postgres from "npm:postgres@3.4.5";
import { allowedOrigin } from "../customer-api/api.ts";
import { dbCode, last4, readAsk, vaultName, zaincashBase, zaincashCheck } from "./gateway.ts";

const URL_ = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const LIVE = Deno.env.get("ZAINCASH_LIVE_URL");
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });

type Owner = { id_business: number; id_staff: number; secret_id: string | null; is_test_mode: boolean | null };

Deno.serve(async (req) => {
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
  if (!authorization) return reply(401, { code: "NO_PERMISSION" });
  const ask = readAsk(await req.json().catch(() => null));
  if (!ask) return reply(400, { code: "INVALID_VALUE" });

  try {
    // the caller's own login, checked by the database: only the business's owner, with a fresh email login
    const who = await fetch(`${URL_}/rest/v1/rpc/payment_gateway_owner`, { method: "POST",
      headers: { apikey: ANON, authorization, "content-type": "application/json" }, body: JSON.stringify({ p_provider: ask.provider }) });
    if (!who.ok) {
      let code = "NO_PERMISSION";
      try { code = (JSON.parse((await who.json() as { details?: string }).details ?? "{}") as { code?: string }).code ?? code; } catch { /* keep */ }
      return reply(who.status === 401 ? 401 : 403, { code });
    }
    const owner = await who.json() as Owner;

    const saved = owner.secret_id
      ? (await sql`SELECT g.settings ->> 'client_id' AS client_id, s.decrypted_secret AS secret
                     FROM public.business_payment_gateway g JOIN vault.decrypted_secrets s ON s.id = g.secret_id
                    WHERE g.id_business = ${owner.id_business} AND g.provider = ${ask.provider}`)[0] as { client_id: string; secret: string } | undefined
      : undefined;

    if (ask.action === "test") {
      if (!saved) return reply(404, { code: "NOT_FOUND" });
      const base = zaincashBase(owner.is_test_mode !== false, LIVE);
      if (!base) return reply(503, { code: "GATEWAY_LIVE_UNAVAILABLE" });
      const check = await zaincashCheck(base, saved.client_id, saved.secret);
      if (check === "unreachable") return reply(502, { code: "GATEWAY_UNREACHABLE" });
      const [row] = await sql.begin(async (tx) => {
        await tx`SET LOCAL ROLE fasolya_payments`;
        return await tx`SELECT public.record_payment_gateway_test(${owner.id_business}, ${ask.provider}, ${check === "ok"}) AS r`;
      });
      return reply(200, row.r as object);
    }

    const secret = ask.secret ?? saved?.secret ?? null;
    if (!secret) return reply(400, { code: "SECRET_REQUIRED" });
    const base = zaincashBase(ask.testMode, LIVE);
    if (!base) return reply(503, { code: "GATEWAY_LIVE_UNAVAILABLE" });
    const check = await zaincashCheck(base, ask.clientId, secret);
    if (check === "refused") return reply(422, { code: "GATEWAY_REFUSED" });
    if (check === "unreachable") return reply(502, { code: "GATEWAY_UNREACHABLE" });

    // ZainCash accepted them: the secret into the Vault and the account saved, in one transaction (both, or neither)
    const save = () => sql.begin(async (tx) => {
      let secretId = owner.secret_id;
      if (ask.secret && secretId) {
        await tx`SELECT vault.update_secret(${secretId}::uuid, ${ask.secret})`;
      } else if (ask.secret) {
        const name = vaultName(owner.id_business, ask.provider);
        const [old] = await tx`SELECT id FROM vault.secrets WHERE name = ${name}`;   // left by a save whose row was refused
        if (old) { secretId = old.id as string; await tx`SELECT vault.update_secret(${secretId}::uuid, ${ask.secret})`; }
        else secretId = ((await tx`SELECT vault.create_secret(${ask.secret}, ${name}, 'Fasolya: a business''s payment secret') AS id`)[0]).id as string;
      }
      await tx`SET LOCAL ROLE fasolya_payments`;
      const [row] = await tx`SELECT public.save_payment_gateway(${owner.id_business}, ${owner.id_staff}, ${ask.provider},
        ${sql.json({ client_id: ask.clientId })}, ${ask.testMode}, ${secretId}::uuid, ${last4(secret)}) AS r`;
      return row.r as { is_enabled: boolean };
    });
    let saved2: { is_enabled: boolean };
    try { saved2 = await save(); } catch (e) {
      // two saves at the same moment both made the Vault secret: the second finds it the next time
      if ((e as { code?: string }).code !== "23505") throw e;
      saved2 = await save();
    }
    return reply(200, { ok: true, is_enabled: saved2.is_enabled });
  } catch (e) {
    const code = dbCode(e);
    if (code) return reply(code === "NO_PERMISSION" ? 403 : 400, { code });
    console.error("payment-gateway failed", e instanceof Error ? e.message : e);
    return reply(500, { code: "PAYMENTS_UNAVAILABLE" });
  }
});
