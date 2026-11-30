// shop-pc/server/src/errorlog.ts — WHO LOGS A FAILED ACTION (sql/RULES.md): after a staff call failed and the database
// undid it, the server writes it to the developer's error log in a new transaction, as its own role
// (fasolya_local_server, 0155). The business and the staff member come from the login, never from the request. The
// inputs are kept so the developer can see what was sent, without passwords, hashes, tokens, chat text, phones or
// addresses.
import type { Database } from "./db.ts";
import type { Claims } from "./jwt.ts";

const SECRET = /password|token|hash|^p_body$|delivery_phone|delivery_address/i;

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
