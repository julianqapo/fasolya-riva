// cloud/functions/staff-login/index.ts — the signing function (TOKEN SIGNING RULE, design notes): the cloud's one place
// that turns a staff or owner POS login (link name + username + password) into a login the cloud trusts. It asks the
// database (check_staff_password, as the role fasolya_login: LOGIN TRY LIMIT RULE) and, only on its yes, signs a
// 12-hour login with the project's signing key, which lives only here (secret FASOLYA_JWT_PRIVATE_KEY). It never reads a password
// hash and never signs claims the request sent. Called by the staff app's login page and by a shop PC in
// cloud mode for its tablets (shop-pc/server/src/tablets/proxy.ts). Kind "server": a shop PC the owner approved asks for its device and sync logins (TOKEN
// SIGNING RULE b) with its own secret (SHOP PC SECRET RULE), checked by check_local_server; it asks again every day, and a
// PC switched off gets nothing.
import postgres from "npm:postgres@3.4.5";
import { readText } from "../customer-api/api.ts";
import { allowedOrigin, claimsFor, clientAddress, readInput, readServerSecret, readSigningKey, serverClaimsFor, signJwt } from "./login.ts";

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });
const KEY = await readSigningKey(Deno.env.get("FASOLYA_JWT_PRIVATE_KEY"));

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
  if (!KEY) return reply(503, { code: "LOGIN_UNAVAILABLE" });   // the key was not set up (or is not an ES256 key): no login is signed

  // a link name, a username and a password, or a shop PC's secret: read only up to 4 KB, also when the request names no size
  // (customer-api/api.ts: readText)
  const text = await readText(req.body, 4096).catch(() => "");
  if (text === null) return reply(413, { code: "INVALID_VALUE" });
  let body: unknown = null;
  try { body = JSON.parse(text); } catch { /* not JSON: refused just below */ }
  const secret = readServerSecret(body);
  if (secret) {
    try {
      const answer = await sql.begin(async (tx) => {
        await tx`SET LOCAL ROLE fasolya_login`;
        const [row] = await tx`SELECT public.check_local_server(${secret}) AS r`;
        return row.r as { ok: boolean; code?: string; id_business?: number; slug?: string; type?: string; sync_type?: string; switch_requested_to?: string | null;
          id_local_server?: string; asked_by?: string; asked_at?: string };
      });
      // waiting for the owner: the setup page shows which business was asked, by whom and when
      if (!answer.ok) return reply(403, { code: answer.code ?? "SERVER_NOT_ACTIVE", slug: answer.slug, asked_by: answer.asked_by, asked_at: answer.asked_at });
      const now = Math.floor(Date.now() / 1000);
      const server = serverClaimsFor(Number(answer.id_business), String(answer.id_local_server), "server", now, crypto.randomUUID());
      const sync = serverClaimsFor(Number(answer.id_business), String(answer.id_local_server), "sync", now, crypto.randomUUID());
      return reply(200, { server_token: await signJwt(server, KEY), sync_token: await signJwt(sync, KEY), expires_at: server.exp,
        id_business: answer.id_business, slug: answer.slug, type: answer.type, sync_type: answer.sync_type, switch_requested_to: answer.switch_requested_to ?? null });
    } catch (e) {
      console.error("server login failed", e instanceof Error ? e.message : e);
      return reply(500, { code: "LOGIN_UNAVAILABLE" });
    }
  }
  const input = readInput(body);
  if (!input) return reply(400, { code: "INVALID_VALUE" });
  const address = clientAddress(req.headers);
  if (!address) return reply(400, { code: "INVALID_VALUE" });

  try {
    // the check and its wrong-try count are saved in one transaction, as the role that may call only this function
    const answer = await sql.begin(async (tx) => {
      await tx`SET LOCAL ROLE fasolya_login`;
      const [row] = await tx`SELECT public.check_staff_password(${input.slug}, ${input.username}, ${input.password}, ${address}::inet) AS r`;
      return row.r as { ok: boolean; id_business?: number; id_staff?: number; is_admin?: boolean; code?: string; retry_after?: string };
    });
    if (!answer.ok) return reply(401, { code: answer.code ?? "WRONG_LOGIN", retry_after: answer.retry_after ?? null });
    const now = Math.floor(Date.now() / 1000);
    const claims = claimsFor(Number(answer.id_business), Number(answer.id_staff), now, crypto.randomUUID());
    return reply(200, { token: await signJwt(claims, KEY), expires_at: claims.exp, is_admin: !!answer.is_admin });
  } catch (e) {
    console.error("staff-login failed", e instanceof Error ? e.message : e);   // never the password
    return reply(500, { code: "LOGIN_UNAVAILABLE" });
  }
});
