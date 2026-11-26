// shared/services/errors.ts — how a failed service call reaches a page (CLAUDE.md section 9): always as a DbError with
// the database's error code (ERROR LAYERS RULE: NO_PERMISSION, ORDER_NOT_PENDING, …), never as raw text. The page maps
// the code to a translated message. TIMEOUT and OFFLINE are the app's own codes, for a reply that never came.

export class DbError extends Error {
  readonly code: string;
  /** When a refusal says how long to wait (LOGIN_BLOCKED): the time it may be tried again. */
  retryAt?: Date;
  constructor(code: string, message = code) { super(message); this.name = "DbError"; this.code = code; }
}

/** The code of any failure: a DbError's own, or UNKNOWN for anything else (a bug), so the page still shows a message. */
export function errorCode(e: unknown): string {
  return e instanceof DbError ? e.code : "UNKNOWN";
}

/** No endless loading (CLAUDE.md section 9): a request that has not answered in `ms` fails with TIMEOUT, and the page
 *  shows "Try again". The request itself may still finish on the server; the database refuses a second one that no
 *  longer fits (REQUEST VALIDATION RULE), e.g. approving an order twice gives ORDER_NOT_PENDING. */
export function withTimeout<T>(request: Promise<T>, ms = 10_000): Promise<T> {
  let timer: ReturnType<typeof setTimeout>;
  const timeout = new Promise<never>((_, reject) => { timer = setTimeout(() => reject(new DbError("TIMEOUT")), ms); });
  return Promise.race([request, timeout]).finally(() => clearTimeout(timer));
}
