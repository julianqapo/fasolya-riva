// cloud/functions/customer-api/api.ts — the parts of the customer cloud API that need no server: which database
// functions a customer may ask it to run (every customer write, WHO LOGS A FAILED ACTION), reading the request, what of
// a failure may be written to the developer's error log (never chat text, phones or addresses: CUSTOMER CHAT RULE,
// CUSTOMER ACCOUNT DELETION RULE), and how serious it is. Plain TypeScript, so the same code runs in the Edge Function
// and in the tests.

/** Every customer function that writes. Reads (get_*, list_*, search_businesses) go straight to the database: a failed
 *  read changes nothing, so there is nothing to log. Why a list: the API runs only what is named here, so a request can
 *  never reach a staff function or an internal one through it. */
export const WRITES = new Set([
  "register_customer", "update_my_profile", "set_my_photo", "set_enable_chat", "set_my_customer_language", "set_my_customer_email", "delete_customer_account",
  "add_contact", "remove_contact", "add_location", "remove_location",
  "add_favourite_business", "remove_favourite_business",
  "checkout_order", "cancel_pending_order", "restore_cancelled_order",
  "join_reservation", "leave_table", "ask_for_bill",
  "create_gift_wish", "gift_wish",
  "request_chat", "answer_chat", "send_chat_message", "set_chat_key", "block_customer", "unblock_customer",
  "answer_debt", "answer_debt_request", "save_push_subscription", "remove_push_subscription",
]);

/** Inputs never written to the error log: chat text, phones and addresses (WHO LOGS A FAILED ACTION). */
const SECRET_INPUTS = new Set(["p_body", "p_ciphertext", "p_iv", "p_phone_number", "p_street", "p_unit_number", "p_delivery_phone", "p_delivery_address",
  "p_endpoint", "p_p256dh", "p_auth_secret"]);

export type Call = { fn: string; args: Record<string, unknown> };

/** The request, checked for shape only (the database checks everything else): a known write and an object of inputs
 *  whose names are p_… . A request over 64 KB is refused before this (readText, below). */
export function readCall(body: unknown): Call | null {
  if (!body || typeof body !== "object") return null;
  const b = body as Record<string, unknown>;
  if (typeof b.fn !== "string" || !WRITES.has(b.fn)) return null;
  const args = b.args ?? {};
  if (typeof args !== "object" || args === null || Array.isArray(args)) return null;
  if (!Object.keys(args).every((k) => /^p_[a-z0-9_]{1,40}$/.test(k))) return null;
  return { fn: b.fn, args: args as Record<string, unknown> };
}

/** The most the error log keeps of one failed call, in characters: all its inputs together, one of them, and the message. */
const KEPT_INPUTS = 2048, KEPT_ONE = 1500, KEPT_MESSAGE = 500;
/** Text cut to `most` characters, with its real length; never in the middle of an emoji (half of one cannot be saved). */
const cut = (text: string, most: number) =>
  text.length <= most ? text : `${text.slice(0, most).replace(/[\uD800-\uDBFF]$/, "")}… (${text.length} characters)`;

/** The inputs as they may be logged: secrets replaced by "(hidden)", a long one cut, and what no longer fits only counted
 *  (ERROR FLOOD RULE). Why: a request may be 64 KB, the customer chooses what is in it, and a row is kept for good. */
export function loggableInputs(args: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  let left = KEPT_INPUTS, dropped = 0;
  for (const [k, v] of Object.entries(args)) {
    const text = JSON.stringify(v) ?? "null";
    const kept = SECRET_INPUTS.has(k) ? "(hidden)" : text.length <= KEPT_ONE ? v : cut(text, KEPT_ONE);
    const size = k.length + (JSON.stringify(kept) ?? "null").length;
    if (size > left) { dropped++; continue; }
    left -= size;
    out[k] = kept;
  }
  if (dropped) out["(left out)"] = `${dropped} inputs`;
  return out;
}

/** The database's message as it may be logged: cut, since it can repeat what the customer sent. */
export const loggableMessage = (message: string | null | undefined): string => cut(message ?? "", KEPT_MESSAGE);

/** The business the call was for (0 = an account action with no business), from its own input only for the log. */
export function businessOf(args: Record<string, unknown>): number {
  const n = Number(args.p_id_business);
  return Number.isSafeInteger(n) && n > 0 ? n : 0;
}

/** A guard's refusal (check_violation, SQLSTATE 23514, raised by fn_raise) is a normal mistake → 'info'; anything else
 *  is unexpected, probably a bug → 'critical' (WHO LOGS A FAILED ACTION, Severity). */
export function severityOf(sqlstate: string | undefined): "info" | "critical" {
  return sqlstate === "23514" ? "info" : "critical";
}

/** The database's own code from the error's detail (ERROR LAYERS RULE), else the SQLSTATE. */
export function codeOf(e: { code?: string; details?: string | null }): string {
  try {
    const d = e.details ? JSON.parse(e.details) as { code?: unknown } : null;
    if (d && typeof d.code === "string") return d.code;
  } catch { /* not ours */ }
  return e.code ?? "UNKNOWN";
}

/** What the login says about itself, read without checking it: the database checks the login itself. */
function claimsOf(authorization: string | null): Record<string, unknown> | null {
  const part = (authorization?.replace(/^Bearer\s+/i, "") ?? "").split(".")[1];
  if (!part) return null;
  try {
    const json = JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/")));
    return json && typeof json === "object" && !Array.isArray(json) ? json as Record<string, unknown> : null;
  } catch { return null; }
}

/** Whether the login is a person's own: one Supabase Auth gave out, which always carries its session (session_id). A
 *  login the signing function made (a staff member's POS login, a shop PC's) carries none and is refused before the
 *  database is asked (ERROR FLOOD RULE). Why: such a login gets a new random id every time it is made, so the limit of
 *  20 logged errors an hour per person never counted it. Example: someone signs up a business, logs in at the till again
 *  and again, and sends 20 broken calls with each login; the developer's log fills as if there were no limit. An owner
 *  who uses the customer app has an email login and is let through (ONE LOGIN TWO APPS RULE). */
export function personLogin(authorization: string | null): boolean {
  const c = claimsOf(authorization);
  return !!c && typeof c.session_id === "string" && c.session_id !== "";
}

/** The customer's id from the login the database already accepted (its "sub"). Only read after the database ran the
 *  call, so a forged login never reaches the log. */
export function customerOf(authorization: string | null): string | null {
  const sub = claimsOf(authorization)?.sub;
  return typeof sub === "string" && /^[0-9a-f-]{36}$/i.test(sub) ? sub : null;
}

/** The most one request may be, in bytes (a chat message is at most 1000 characters). */
export const MOST_BYTES = 65_536;

/** The request's text, read only up to `most` bytes; null when it is longer. Why not the Content-Length line alone: a
 *  request may come without one (sent in pieces), and was then read whole however long. Example: a script sends 50 MB in
 *  pieces; reading stops after 64 KB and the rest is never taken. */
export async function readText(body: ReadableStream<Uint8Array> | null, most = MOST_BYTES): Promise<string | null> {
  if (!body) return "";
  const reader = body.getReader(), parts: Uint8Array[] = [];
  for (let size = 0;;) {
    const { done, value } = await reader.read();
    if (done) break;
    if ((size += value.byteLength) > most) { await reader.cancel().catch(() => undefined); return null; }
    parts.push(value);
  }
  return await new Blob(parts as BlobPart[]).text();
}

/** Only Fasolya's own addresses may call it from a browser (go.fasolya.com, and localhost while developing). */
export function allowedOrigin(origin: string | null): string | null {
  if (!origin) return null;
  return /^https:\/\/([a-z0-9-]+\.)*fasolya\.com$/.test(origin) || /^http:\/\/([a-z0-9-]+\.)?localhost:\d+$/.test(origin) ? origin : null;
}
