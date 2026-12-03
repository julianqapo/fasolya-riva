// shop-pc/server/src/errorlog.ts — WHO LOGS A FAILED ACTION (sql/RULES.md): after a staff call failed and the database
// undid it, the server writes it to the developer's error log in a new transaction, as its own role
// (fasolya_local_server, 0155). The business and the staff member come from the login, never from the request. The
// inputs are kept so the developer can see what was sent, without passwords, hashes, tokens, chat text, phones, emails
// or addresses, and without what was typed in a search.
import type { Database } from "./db.ts";
import type { Claims } from "./jwt.ts";

/** Hidden by what it is, under any name. Why not exact names: only delivery_phone was listed, so a refused booking sent the
 *  guest's p_booker_phone to the developer's log on the cloud. A search too: staff find a customer by typing their phone.
 *  errorlog.test.ts refuses a new text input that is neither hidden here nor on its list of what may be read. */
const SECRET = /password|token|hash|^p_body$|phone|email|address|street|unit_number|search|endpoint|p256dh|secret/i;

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

/** A failure nobody foresaw, caught by the net under every door and background job (guard.ts); at most once an hour per cause. */
export async function logProgramError(db: Database, idBusiness: number, what: string, e: Error): Promise<void> {
  await db.asLogin("fasolya_local_server", {}, (query) => query(
    "SELECT public.log_system_error($1, 'cron_job', 'PROGRAM_ERROR', $2, $3::jsonb, 'critical')",
    [idBusiness, `${what} failed on the shop PC; the program went on`, JSON.stringify({ reason: e.message.slice(0, 500), where: (e.stack ?? "").split("\n").slice(1, 4).map((l) => l.trim()) })]));
}

/** Writes the row; a failure to log is reported on the console and never changes the answer the tablet gets. */
export async function logFailedCall(db: Database, fn: string, inputs: unknown, claims: Claims, err: DbFailure): Promise<void> {
  try {
    await db.asLogin("fasolya_local_server", {}, (query) => query(
      "SELECT public.log_system_error($1, $2::public.error_source, $3, $4, $5::jsonb, $6::public.error_severity, $7, $8, $9)",
      errorEntry(fn, inputs, claims, err)));
  } catch (e) {
    console.error("could not write the error log:", (e as Error).message);
  }
}
