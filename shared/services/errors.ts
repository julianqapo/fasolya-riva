// shared/services/errors.ts — how a failed service call reaches a page (CLAUDE.md section 9): always as a DbError with
// the database's error code (ERROR LAYERS RULE: NO_PERMISSION, ORDER_NOT_PENDING, …), never as raw text. The page maps
// the code to a translated message. TIMEOUT and OFFLINE are the app's own codes, for a reply that never came; DATABASE_AWAY is the
// shop PC's, from any call, while its database does not answer; DATABASE_BUSY, while it answers but every connection is at work.

export class DbError extends Error {
  readonly code: string;
  /** When a refusal says how long to wait (LOGIN_BLOCKED): the time it may be tried again. */
  retryAt?: Date;
  /** When a refusal names the bill it is about (ALREADY_ON_BILL, CUSTOMER_CANCELLED_ON_BILL from the shop PC): its number,
   *  so the message can say which bill to open. */
  bill?: number;
  constructor(code: string, message = code) { super(message); this.name = "DbError"; this.code = code; }
}

/** The code of any failure: a DbError's own, or UNKNOWN for anything else (a bug), so the page still shows a message.
 *  An UNKNOWN is written to the console with its real cause, so the developer can give it its own code and message
 *  (CLEAR ERRORS, CLAUDE.md section 9). */
export function errorCode(e: unknown): string {
  if (e instanceof DbError && e.code !== "UNKNOWN") return e.code;
  console.error("[CLEAR ERRORS] a failure with no code of its own:", e);
  return "UNKNOWN";
}

/** No endless loading (CLAUDE.md section 9): a request that has not answered in `ms` fails with TIMEOUT, and the page
 *  shows "Try again". The request itself may still finish on the server; the database refuses a second one that no
 *  longer fits (REQUEST VALIDATION RULE), e.g. approving an order twice gives ORDER_NOT_PENDING. */
export function withTimeout<T>(request: Promise<T>, ms = 10_000): Promise<T> {
  let timer: ReturnType<typeof setTimeout>;
  const timeout = new Promise<never>((_, reject) => { timer = setTimeout(() => reject(new DbError("TIMEOUT")), ms); });
  return Promise.race([request, timeout]).finally(() => clearTimeout(timer));
}

/** Whether "Try again" can help with this error (an `error.CODE` key): a refusal for who the person is (no right to it, an
 *  account switched off) answers the same every time, so the page shows only its words. Example: a waiter opens Expenses,
 *  is told to ask the owner, and a Try again beside it only refused again (owner, 2026-12-06). */
export const retryHelps = (key: string | null | undefined) => !/(^|\.)(NO_PERMISSION|STAFF_INACTIVE)$/.test(key ?? "");
