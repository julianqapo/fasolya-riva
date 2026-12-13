// shop-pc/server/src/cloud/errorlog.ts — WHO LOGS A FAILED ACTION (sql/RULES.md): after a staff call failed and the database
// undid it, the server writes it to the developer's error log in a new transaction, as its own role
// (fasolya_local_server, 0155). The business and the staff member come from the login, never from the request. The
// inputs are kept so the developer can see what was sent, without passwords, hashes, tokens, chat text, phones, emails
// or addresses, and without what was typed in a search.
import { DatabaseAway, type Database } from "../database/db.ts";
import { failed } from "../tablets/guard.ts";
import type { Claims } from "../tablets/jwt.ts";

/** Hidden by what it is, under any name. Why not exact names: only delivery_phone was listed, so a refused booking sent the
 *  guest's p_booker_phone to the developer's log on the cloud. A search too: staff find a customer by typing their phone.
 *  errorlog.test.ts refuses a new text input that is neither hidden here nor on its list of what may be read. */
const SECRET = /password|token|hash|^p_body$|^p_ciphertext$|^p_iv$|phone|email|address|street|unit_number|search|endpoint|p256dh|secret/i;   // a locked chat message too (0298)

/** The inputs with every secret or private value replaced, at any depth. */
export function redact(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(redact);
  if (value && typeof value === "object")
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, SECRET.test(k) ? "[left out]" : redact(v)]));
  return value;
}

export type DbFailure = { code: string; message?: string; detail?: string };

/** log_system_error's inputs for one failed call: the guard's own code, table and row when its detail names them
 *  (ERROR LAYERS RULE), else the SQLSTATE. A guard's refusal is a normal mistake ('info'); anything else is unexpected
 *  ('critical', it alerts the developer). */
export function errorEntry(fn: string, inputs: unknown, claims: Claims, err: DbFailure): unknown[] {
  let detail: { code?: unknown; table?: unknown; id?: unknown } = {};
  try { detail = err.detail ? JSON.parse(err.detail) : {}; } catch { /* a detail that is not ours */ }
  const code = typeof detail.code === "string" ? detail.code : err.code;
  return [claims.id_business, "api", code, err.message ?? "", JSON.stringify({ function: fn, inputs: redact(inputs) }),
    err.code === "23514" ? "info" : "critical", typeof detail.table === "string" ? detail.table : null,
    Number.isSafeInteger(detail.id) ? detail.id : null, claims.id_staff];
}

/** The shop PC's own problem in the developer's error log: its certificate is not renewed (https.ts; a new one is tried every
 *  hour). 'critical' in the last week, or with none at all. Sent to the cloud by the log worker (logs.ts). */
export async function logCertificateNotRenewed(db: Database, idBusiness: number, days: number | null, reason: string): Promise<void> {
  const left = days === null ? "this shop PC has no certificate: no tablet can open its secure address"
    : `the shop PC's certificate is not renewed, ${Math.max(days, 0)} days left`;
  await db.asLogin("fasolya_local_server", {}, (query) => query(
    "SELECT public.log_system_error($1, 'cron_job', 'CERTIFICATE_NOT_RENEWED', $2, $3::jsonb, $4::public.error_severity)",
    [idBusiness, left, JSON.stringify({ days_left: days, reason: reason.slice(0, 500) }), days === null || days < 7 ? "critical" : "warning"]));
}

/** LOCAL CLOCK RULE (clock.ts): this PC's clock is more than 5 minutes off the cloud's. */
export async function logClockDrift(db: Database, idBusiness: number, here: Date, cloud: Date): Promise<void> {
  const minutes = Math.round((here.getTime() - cloud.getTime()) / 60_000);
  await db.asLogin("fasolya_local_server", {}, (query) => query(
    "SELECT public.log_system_error($1, 'sync', 'SYNC_CLOCK_DRIFT', $2, $3::jsonb, 'warning')",
    [idBusiness, `the shop PC's clock is ${Math.abs(minutes)} minutes ${minutes > 0 ? "ahead of" : "behind"} the cloud's`,
      JSON.stringify({ here: here.toISOString(), cloud: cloud.toISOString(), minutes })]));
}

/** The setup page's port is held by another program on the PC (port.ts). */
export async function logPortBusy(db: Database, idBusiness: number, port: number, reason: string): Promise<void> {
  await db.asLogin("fasolya_local_server", {}, (query) => query(
    "SELECT public.log_system_error($1, 'cron_job', 'PORT_BUSY', $2, $3::jsonb, 'warning')",
    [idBusiness, `another program on the shop PC uses port ${port}: its setup page does not open on the PC itself`, JSON.stringify({ port, reason })]));
}

/** The PC's database had stopped and the program started it again (database-watch.ts). `at`: when it was found stopped. */
export async function logDatabaseRestarted(db: Database, idBusiness: number, at: Date): Promise<void> {
  await db.asLogin("fasolya_local_server", {}, (query) => query(
    "SELECT public.log_system_error($1, 'cron_job', 'DATABASE_RESTARTED', $2, $3::jsonb, 'warning')",
    [idBusiness, "the shop PC's database had stopped; the program started it again", JSON.stringify({ at: at.toISOString() })]));
}

/** A failure nobody foresaw, caught by the net under every door and background job (guard.ts); at most once an hour per cause.
 *  A database that did not answer has its own code and is only a warning: it restarts for its fixes too, and this is written once
 *  it answers again. `at`: when it happened. */
export async function logProgramError(db: Database, idBusiness: number, what: string, e: Error, at: Date): Promise<void> {
  const away = e instanceof DatabaseAway;
  await db.asLogin("fasolya_local_server", {}, (query) => query(
    "SELECT public.log_system_error($1, 'cron_job', $2, $3, $4::jsonb, $5::public.error_severity)",
    [idBusiness, away ? e.code : "PROGRAM_ERROR", `${what} failed on the shop PC${away ? (e.code === "DATABASE_BUSY" ? ": its database was too busy" : ": its database did not answer") : "; the program went on"}`,
      // PostgreSQL stores no zero character, and garbage may hold one
      JSON.stringify({ reason: e.message.replaceAll("\0", "").slice(0, 500), at: at.toISOString(), where: (e.stack ?? "").split("\n").slice(1, 4).map((l) => l.trim().replaceAll("\0", "")) }),
      away ? "warning" : "critical"]));
}
/** The failures already in the error log as a failed call: the net does not tell them a second time (server.ts). */
export const logged = new WeakSet<object>();

/** Writes the row; a failure to log is told like any other (guard.ts) and never changes the answer the tablet gets. */
export async function logFailedCall(db: Database, fn: string, inputs: unknown, claims: Claims, err: DbFailure): Promise<void> {
  logged.add(err);
  try {
    await db.asLogin("fasolya_local_server", {}, (query) => query(
      "SELECT public.log_system_error($1, $2::public.error_source, $3, $4, $5::jsonb, $6::public.error_severity, $7, $8, $9)",
      errorEntry(fn, inputs, claims, err)));
  } catch (e) {
    failed(`logging the refused call ${fn} (${err.code})`, e);
  }
}
