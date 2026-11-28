// cloud/functions/customer-api/index.ts — the customer cloud API: every customer write (checkout, joining a table,
// a chat message, adding a phone…) goes through here, never straight from the phone to the database (WHO LOGS A FAILED
// ACTION). It runs the named database function AS the customer (their own login, passed on, so the database's checks
// and auth.uid() are exactly as on a direct call), and when the database refuses, it writes the failure to the
// developer's error log in a separate step, after the failed action was undone. Why: a direct call's error goes back to
// the phone and nothing is logged, and the phone may not write the log itself (anyone could flood it with fake errors).
// Called by the customer app (apps/customer) through shared/services/customer/supabase.
import postgres from "npm:postgres@3.4.5";
import { createClient } from "npm:@supabase/supabase-js@2.119.2";
import { allowedOrigin, businessOf, codeOf, customerOf, loggableInputs, readCall, severityOf } from "./api.ts";

const URL = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });

Deno.serve(async (req) => {
  const origin = allowedOrigin(req.headers.get("origin"));
  const cors: Record<string, string> = origin
    ? { "Access-Control-Allow-Origin": origin, "Access-Control-Allow-Headers": "content-type, apikey, authorization, x-client-info",
        "Access-Control-Allow-Methods": "POST, OPTIONS", Vary: "Origin" }
    : {};
  const reply = (status: number, body: unknown) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" } });

  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return reply(405, { message: "POST only", details: JSON.stringify({ code: "INVALID_VALUE" }) });
  if (Number(req.headers.get("content-length") ?? 0) > 65_536) return reply(413, { message: "too large", details: JSON.stringify({ code: "INVALID_VALUE" }) });
  const authorization = req.headers.get("authorization");
  if (!authorization) return reply(401, { message: "no login", details: JSON.stringify({ code: "NO_PERMISSION" }) });

  const call = readCall(await req.json().catch(() => null));
  if (!call) return reply(400, { message: "not a customer write", details: JSON.stringify({ code: "INVALID_VALUE" }) });

  // the customer's own login is passed on: the database sees exactly who calls, as on a direct call
  const db = createClient(URL, ANON, { global: { headers: { Authorization: authorization } }, auth: { persistSession: false } });
  const { data, error } = await db.rpc(call.fn, call.args);
  if (!error) return reply(200, data);

  // a forged or expired login never reaches the database (PostgREST answers PGRST3xx): nothing to log
  if (!error.code?.startsWith("PGRST")) {
    try {
      await sql`SELECT public.log_system_error(${businessOf(call.args)}, 'api', ${codeOf(error)}, ${error.message ?? ""},
        ${sql.json({ function: call.fn, inputs: loggableInputs(call.args) })}, ${severityOf(error.code)}::public.error_severity,
        NULL, NULL, NULL, ${customerOf(authorization)}::uuid)`;
    } catch (e) { console.error("customer-api: could not log", e instanceof Error ? e.message : e); }
  }
  // the same shape as the database's own answer, so the app reads the code the same way (ERROR LAYERS RULE)
  return reply(400, { message: error.message, details: error.details ?? null, code: error.code ?? null });
});
