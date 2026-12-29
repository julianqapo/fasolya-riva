// cloud/functions/customer-signup/index.ts — makes a customer account when "Use Face ID or fingerprint" found no passkey of
// ours on the phone (PASSKEY SIGN-UP RULE). Supabase lets a login add a passkey only when it has a confirmed email, and the
// customer typed none, so this function makes the login with a stand-in address only Fasolya owns (signup.ts), marks it
// confirmed, and hands the phone a signed-in session; the phone then saves its passkey (Face ID or the fingerprint) in the
// same tap. When the finger is not placed, the phone asks again with {"cancel": true} and its session, and this function
// removes that login at once, if it is a stand-in with no passkey and no account (owner, 2026-12-12: nothing is kept without
// the finger).
// Each account is counted by the address it came from first (note_passkey_signup: 30 an hour, SIGNUP_LIMIT), so a script
// cannot make thousands. A login whose cancel never came (the phone went off) is removed after a day, a few on each call.
// Deployed with JWT checking off: it is how a person without a login gets one. Called by the customer app's login page
// (shared/services/supabase/passkey.ts).
import postgres from "npm:postgres@3.4.5";
import { createClient } from "npm:@supabase/supabase-js@2.119.2";
import { allowedOrigin, readText } from "../customer-api/api.ts";
import { clientAddress } from "../staff-login/login.ts";
import { askOf, bearer, dbCode, ORPHAN_AFTER_HOURS, STAND_IN_DOMAIN, standInEmail } from "./signup.ts";

const URL = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });
const admin = createClient(URL, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });

Deno.serve(async (req) => {
  const origin = allowedOrigin(req.headers.get("origin"));
  const cors: Record<string, string> = origin
    ? { "Access-Control-Allow-Origin": origin, "Access-Control-Allow-Headers": "content-type, apikey, authorization, x-client-info",
        "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }
    : {};
  const reply = (status: number, body: unknown) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" } });

  try {
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    if (req.method !== "POST") return reply(405, { code: "INVALID_VALUE" });
    if (Number(req.headers.get("content-length") ?? 0) > 1024) return reply(413, { code: "INVALID_VALUE" });
    // read only up to the limit: a request sent in pieces names no size (customer-api/api.ts: readText)
    const text = await readText(req.body, 1024).catch(() => null);
    if (text === null) return reply(413, { code: "INVALID_VALUE" });
    const ask = askOf(text);
    if (!ask) return reply(400, { code: "INVALID_VALUE" });
    if (ask === "cancel") return reply(...await cancel(bearer(req.headers.get("authorization"))));
    const address = clientAddress(req.headers);
    if (!address) return reply(400, { code: "INVALID_VALUE" });

    // counted before anything is made; the 31st from this address in an hour is refused
    try { await sql`SELECT public.note_passkey_signup(${address}::inet)`; }
    catch (e) {
      const code = dbCode(e);
      if (code === "SIGNUP_LIMIT") return reply(429, { code });
      if (code === "INVALID_VALUE") return reply(400, { code });
      throw e;
    }

    const email = standInEmail(crypto.randomUUID());
    const made = await admin.auth.admin.createUser({ email, email_confirm: true });
    if (made.error || !made.data.user) throw new Error(`createUser: ${made.error?.message ?? "no user"}`);
    const id = made.data.user.id;
    try {
      // a one-time sign-in for this login, used here at once and never sent anywhere
      const link = await admin.auth.admin.generateLink({ type: "magiclink", email });
      const hash = link.data?.properties?.hashed_token;
      if (link.error || !hash) throw new Error(`generateLink: ${link.error?.message ?? "no token"}`);
      const anon = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
      const { data, error } = await anon.auth.verifyOtp({ token_hash: hash, type: "email" });
      if (error || !data.session) throw new Error(`verifyOtp: ${error?.message ?? "no session"}`);
      await removeOrphans();
      return reply(200, { access_token: data.session.access_token, refresh_token: data.session.refresh_token });
    } catch (e) {
      await admin.auth.admin.deleteUser(id).catch(() => undefined);   // nobody can ever sign in to it
      throw e;
    }
  } catch (e) {
    // NOTHING STOPS THE PROGRAM: this caller gets its own code, the developer hears of it
    await log("SIGNUP_UNAVAILABLE", e);
    return reply(503, { code: "SIGNUP_UNAVAILABLE" });
  }
});

/** Face ID was not saved: removes the caller's own login, only a stand-in with no passkey and no customer account; a login
 *  whose passkey was saved after all is kept, and its next sign-in makes the account. Never anyone else's: the login comes
 *  from the caller's own session. */
async function cancel(token: string | null): Promise<[number, unknown]> {
  if (!token) return [401, { code: "NO_PERMISSION" }];
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) return [401, { code: "NO_PERMISSION" }];
  const u = data.user;
  if (!u.email?.toLowerCase().endsWith(`@${STAND_IN_DOMAIN}`)) return [403, { code: "NO_PERMISSION" }];
  const [row] = await sql<{ kept: boolean }[]>`
    SELECT EXISTS (SELECT 1 FROM auth.webauthn_credentials w WHERE w.user_id = ${u.id})
        OR EXISTS (SELECT 1 FROM public.customer c WHERE c.id = ${u.id}) AS kept`;
  if (row?.kept) return [200, { removed: false }];
  const gone = await admin.auth.admin.deleteUser(u.id);
  if (gone.error) throw new Error(`deleteUser: ${gone.error.message}`);
  return [200, { removed: true }];
}

/** Removes up to 20 Face ID accounts older than a day that never got a passkey and never made their account (Face ID was
 *  cancelled, or the phone went off on the way): nobody can sign in to them. A failure here only waits for the next call. */
async function removeOrphans() {
  try {
    const rows = await sql<{ id: string }[]>`
      SELECT u.id FROM auth.users u
       WHERE u.email LIKE ${"%@" + STAND_IN_DOMAIN} AND u.created_at < now() - make_interval(hours => ${ORPHAN_AFTER_HOURS})
         AND NOT EXISTS (SELECT 1 FROM auth.webauthn_credentials w WHERE w.user_id = u.id)
         AND NOT EXISTS (SELECT 1 FROM public.customer c WHERE c.id = u.id)
       LIMIT 20`;
    const failed: string[] = [];
    for (const r of rows) {
      const { error } = await admin.auth.admin.deleteUser(r.id);
      if (error) failed.push(`${r.id}: ${error.message}`);
    }
    if (failed.length) await log("SIGNUP_CLEANUP_FAILED", new Error(`deleteUser failed (${failed.length}): ${failed[0]}`));
  } catch (e) { await log("SIGNUP_CLEANUP_FAILED", e); }
}

async function log(code: string, e: unknown) {
  const message = e instanceof Error ? e.message : String(e);
  console.error(`customer-signup: ${code}`, message);
  try {
    await sql`SELECT public.log_system_error(0, 'api', ${code}, ${message}, ${sql.json({ function: "customer-signup" })},
      'critical'::public.error_severity, NULL, NULL, NULL, NULL)`;
  } catch { /* nothing more to do */ }
}
