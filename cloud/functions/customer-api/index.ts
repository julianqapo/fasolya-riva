// cloud/functions/customer-api/index.ts — the customer cloud API: every customer write (checkout, joining a table,
// a chat message, adding a phone…) goes through here, never straight from the phone to the database (WHO LOGS A FAILED
// ACTION). It runs the named database function AS the customer (their own login, passed on, so the database's checks
// and auth.uid() are exactly as on a direct call), and when the database refuses, it writes the failure to the
// developer's error log in a separate step, after the failed action was undone. Why: a direct call's error goes back to
// the phone and nothing is logged, and the phone may not write the log itself (anyone could flood it with fake errors).
// Called by the customer app (apps/customer) through shared/services/supabase/customer.ts.
import postgres from "npm:postgres@3.4.5";
import { createClient } from "npm:@supabase/supabase-js@2.119.2";
import { MOST_BYTES, allowedOrigin, businessOf, codeOf, customerOf, loggableInputs, loggableMessage, personLogin, readCall, readText, severityOf } from "./api.ts";

const URL = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });
// only for what the database asks after an account is deleted (CUSTOMER ACCOUNT DELETION RULE): its photo files and its login
const admin = createClient(URL, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

Deno.serve(async (req) => {
  const origin = allowedOrigin(req.headers.get("origin"));
  const cors: Record<string, string> = origin
    ? { "Access-Control-Allow-Origin": origin, "Access-Control-Allow-Headers": "content-type, apikey, authorization, x-client-info",
        "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }
    : {};
  const reply = (status: number, body: unknown) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" } });

  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  try {
    if (req.method !== "POST") return reply(405, { message: "POST only", details: JSON.stringify({ code: "INVALID_VALUE" }) });
    const tooLarge = () => reply(413, { message: "too large", details: JSON.stringify({ code: "INVALID_VALUE" }) });
    if (Number(req.headers.get("content-length") ?? 0) > MOST_BYTES) return tooLarge();
    const authorization = req.headers.get("authorization");
    if (!authorization) return reply(401, { message: "no login", details: JSON.stringify({ code: "LOGIN_AGAIN" }) });
    // a staff member's POS login or a shop PC's is no customer's: refused before the database is asked, nothing logged (api.ts)
    if (!personLogin(authorization)) return reply(403, { message: "not a customer's login", details: JSON.stringify({ code: "NO_PERMISSION" }) });

    // read only up to the limit: a request sent in pieces names no size (api.ts: readText)
    const text = await readText(req.body).catch(() => "");
    if (text === null) return tooLarge();
    let body: unknown = null;
    try { body = JSON.parse(text); } catch { /* not JSON: refused just below */ }
    const call = readCall(body);
    if (!call) return reply(400, { message: "not a customer write", details: JSON.stringify({ code: "INVALID_VALUE" }) });

    // the customer's own login is passed on: the database sees exactly who calls, as on a direct call
    const db = createClient(URL, ANON, { global: { headers: { Authorization: authorization } }, auth: { persistSession: false } });
    const { data, error } = await db.rpc(call.fn, call.args);
    if (!error) {
      if (call.fn === "delete_customer_account") await afterDeletion(customerOf(authorization), data as { delete_login?: boolean });
      return reply(200, data);
    }

    // a forged or expired login never reaches the database (PostgREST answers PGRST3xx): nothing to log
    if (!error.code?.startsWith("PGRST")) {
      try {
        await sql`SELECT public.log_system_error(${businessOf(call.args)}, 'api', ${codeOf(error)}, ${loggableMessage(error.message)},
          ${sql.json({ function: call.fn, inputs: loggableInputs(call.args) })}, ${severityOf(error.code)}::public.error_severity,
          NULL, NULL, NULL, ${customerOf(authorization)}::uuid)`;
      } catch (e) { console.error("customer-api: could not log", e instanceof Error ? e.message : e); }
    }
    // the same shape as the database's own answer, so the app reads the code the same way (ERROR LAYERS RULE)
    return reply(400, { message: error.message, details: error.details ?? null, code: error.code ?? null });
  } catch (e) {
    // NOTHING STOPS THE PROGRAM: keep CORS headers on unexpected failures so the browser doesn't report OFFLINE
    console.error("customer-api: unexpected error", e instanceof Error ? e.message : e);
    return reply(500, { message: "internal error", details: JSON.stringify({ code: "UNKNOWN" }) });
  }
});

/** After an account is deleted: the files in its photo folder go (CUSTOMER PHOTO RULE), and its login too when the
 *  database says delete_login (false when the same email owns a business: ONE LOGIN TWO APPS RULE). A failure here is
 *  logged and does not undo the deletion, which already happened in the database. */
async function afterDeletion(id: string | null, answer: { delete_login?: boolean } | null) {
  if (!id) return;
  try {
    const { data: files, error: listErr } = await admin.storage.from("customer-photos").list(id, { limit: 1000 });
    if (listErr) throw new Error(`storage.list: ${listErr.message}`);
    if (files?.length) {
      const { error: remErr } = await admin.storage.from("customer-photos").remove(files.map((f) => `${id}/${f.name}`));
      if (remErr) throw new Error(`storage.remove: ${remErr.message}`);
    }
    if (answer?.delete_login) {
      const { error: delErr } = await admin.auth.admin.deleteUser(id);
      if (delErr) throw new Error(`deleteUser: ${delErr.message}`);
    }
  } catch (e) {
    console.error("customer-api: after deletion", e instanceof Error ? e.message : e);
    try { await sql`SELECT public.log_system_error(0, 'api', 'DELETION_CLEANUP_FAILED', ${e instanceof Error ? e.message : String(e)},
      ${sql.json({ function: "delete_customer_account" })}, 'critical'::public.error_severity, NULL, NULL, NULL, ${id}::uuid)`; } catch { /* nothing more to do */ }
  }
}
