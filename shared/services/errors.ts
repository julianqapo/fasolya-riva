// shared/services/errors.ts — how a failed service call reaches a page (CLAUDE.md section 9): always as a DbError with
// the database's error code (ERROR LAYERS RULE: NO_PERMISSION, ORDER_NOT_PENDING, …), never as raw text. The page maps
// the code to a translated message. TIMEOUT and OFFLINE are the app's own codes, for a reply that never came; DATABASE_AWAY is the
// shop PC's, from any call, while its database does not answer; DATABASE_BUSY, while it answers but every connection is at work.

export class DbError extends Error {
  readonly code: string;
  /** When a refusal says how long to wait (LOGIN_BLOCKED): the time it may be tried again. */
  retryAt?: Date;
  /** True only when the database itself refused the call (fn_raise): its transaction was undone, so nothing was saved. Set in one
   *  place (supabase/errors.ts: toDbError). False for every other failure, where the call may have been saved (FREEZE RULE). */
  refused = false;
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

/** Whether this failure proves that nothing was saved (DbError.refused): the page may let the person correct what they typed. */
export const wasRefused = (e: unknown): boolean => e instanceof DbError && e.refused;
/** A failure of a step before the save itself (the deposit's bill, the new customer of a debt): it says nothing about whether an
 *  earlier try of the save was saved, so it never counts as its refusal. */
export function beforeTheSave(e: unknown): unknown { if (e instanceof DbError) e.refused = false; return e; }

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

/** Whether "Try again" can help with this error (an `error.CODE` key): a refusal for who the person is (no right to it, an
 *  account switched off) answers the same every time, so the page shows only its words. Example: a waiter opens Expenses,
 *  is told to ask the owner, and a Try again beside it only refused again (owner, 2026-12-06). */
export const retryHelps = (key: string | null | undefined) => !/(^|\.)(NO_PERMISSION|STAFF_INACTIVE)$/.test(key ?? "");
