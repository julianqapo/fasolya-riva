// shared/services/errors.ts — how a failed service call reaches a page (CLAUDE.md section 9): always as a DbError with
// the database's error code (ERROR LAYERS RULE: NO_PERMISSION, ORDER_NOT_PENDING, …), never as raw text. The page maps
// the code to a translated message. TIMEOUT and OFFLINE are the app's own codes, for a reply that never came; DATABASE_AWAY is the
// shop PC's, from any call, while its database does not answer; DATABASE_BUSY, while it answers but every connection is at work.

/** The codes that say no answer came: no internet, no answer in time, a server that failed, a shop PC whose database or
 *  cloud does not answer, or whose emergency door closed. Whether the request was run is not known. Every other code is
 *  an answer: the server read the request and refused it. Used where the two must be told apart (sign-in.ts; FREEZE RULE in
 *  request-key.ts). */
export const NO_ANSWER = ["OFFLINE", "TIMEOUT", "UNKNOWN", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];

/** Codes any staff save can answer, whatever the page: fn_block_on_lockdown, the first step of every write, refuses a closed
 *  business (BUSINESS_CLOSED) and, on the shop PC, one locked for its move to the cloud (SYNC_LOCKDOWN) or replaced by
 *  another server (SERVER_REPLACED); fn_mirror_guard refuses writes on the cloud copy of a hybrid business (HYBRID_READ_ONLY).
 *  Every staff page's errorKey knows all four, with the shared words. Why: each page listed its own codes and most lacked
 *  these, so a save on a tablet still open after the owner closed the business (business.closed_at), switched to hybrid, or
 *  on a replaced or moving shop PC, said "Something went wrong". */
export const EVERY_PAGE = ["BUSINESS_CLOSED", "SYNC_LOCKDOWN", "SERVER_REPLACED", "HYBRID_READ_ONLY"];

export class DbError extends Error {
  readonly code: string;
  /** When a refusal says how long to wait (LOGIN_BLOCKED): the time it may be tried again. */
  retryAt?: Date;
  /** When fn_raise names the row a refusal is about (e.g. table "debt_request", id 42): read from its detail JSON. */
  readonly table?: string;
  readonly recordId?: number;
  constructor(code: string, message = code, detail?: { table?: string; id?: number }) {
    super(message); this.name = "DbError"; this.code = code;
    if (detail?.table) this.table = detail.table;
    if (typeof detail?.id === "number" && Number.isSafeInteger(detail.id)) this.recordId = detail.id;
  }
}

/** The code of any failure: a DbError's own, or UNKNOWN for anything else (a bug), so the page still shows a message.
 *  An UNKNOWN is written to the console with its real cause, so the developer can give it its own code and message
 *  (CLEAR ERRORS, CLAUDE.md section 9). */
export function errorCode(e: unknown): string {
  if (e instanceof DbError && e.code !== "UNKNOWN") return e.code;
  console.error("[CLEAR ERRORS] a failure with no code of its own:", e);
  return "UNKNOWN";
}

const noAnswerListeners = new Set<() => void>();
/** Hears every request that got no answer (OFFLINE, TIMEOUT); returns the way to stop. Why: on a shop PC, a tap that got no
 *  answer is the first sign the PC stopped (an update restarting it), so the staff app asks the PC at once instead of at its
 *  next look, up to 15 seconds later (apps/staff/app/shop-pc-move.tsx). */
export function onNoAnswer(listener: () => void): () => void {
  noAnswerListeners.add(listener);
  return () => { noAnswerListeners.delete(listener); };
}
/** Tells every listener a request got no answer; a listener that throws never stops the request's own error. */
export function heardNoAnswer(): void {
  for (const l of noAnswerListeners) { try { l(); } catch { /* the listener's own problem */ } }
}

/** No endless loading (CLAUDE.md section 9): a request that has not answered in `ms` fails with TIMEOUT, and the page
 *  shows "Try again". The request itself may still finish on the server; the database refuses a second one that no
 *  longer fits (REQUEST VALIDATION RULE), e.g. approving an order twice gives ORDER_NOT_PENDING. */
export function withTimeout<T>(request: Promise<T>, ms = 10_000): Promise<T> {
  let timer: ReturnType<typeof setTimeout>;
  const timeout = new Promise<never>((_, reject) => { timer = setTimeout(() => { heardNoAnswer(); reject(new DbError("TIMEOUT")); }, ms); });
  return Promise.race([request, timeout]).finally(() => clearTimeout(timer));
}

/** Whether "Try again" can help with this error (an `error.CODE` key): a refusal for who the person is, a closed or expired
 *  business, a replaced/wrong-mode server, or a missing record answers the same every time, so the page shows only its words.
 *  Example: a waiter opens Expenses, is told to ask the owner, and a Try again beside it only refused again (owner, 2026-12-06). */
export const retryHelps = (key: string | null | undefined) =>
  !/(^|\.)(NO_PERMISSION|STAFF_INACTIVE|CUSTOMER_INACTIVE|BUSINESS_CLOSED|SUBSCRIPTION_EXPIRED|SERVER_REPLACED|CLOUD_ONLY|EMERGENCY_CLOSED|EMAIL_LOGIN_NEEDED|BILL_MISSING|SUPPLIER_MISSING|LOGIN_AGAIN|OTHER_PAGE)$/.test(key ?? "");
