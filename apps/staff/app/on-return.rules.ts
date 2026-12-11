// apps/staff/app/on-return.rules.ts — when a staff page reads again because it may have missed changes (on-return.ts): the
// plain rule, apart from React and the shop PC's poll, so on-return.test.ts tries it without a browser.

/** At most one read again per this many milliseconds: a tablet waking up fires "visible" and "online" together. */
export const QUIET_MS = 2_000;

type Target = Pick<EventTarget, "addEventListener" | "removeEventListener">;

/**
 * Calls `again` when `doc` becomes visible, `win` hears "online", or `back` says the shop PC answers again; never at the
 * start (the page has just read), never twice within QUIET_MS. Returns the way to stop. Plain, so it is tested without a
 * browser; the page uses useOnReturn.
 */
export function whenBack(again: () => void, doc: Target & { visibilityState: string }, win: Target,
  back: (l: () => void) => () => void, now: () => number = Date.now): () => void {
  let last = now();
  const go = () => { if (now() - last < QUIET_MS) return; last = now(); again(); };
  const front = () => { if (doc.visibilityState === "visible") go(); };
  doc.addEventListener("visibilitychange", front);
  win.addEventListener("online", go);
  const stopBack = back(go);
  return () => { doc.removeEventListener("visibilitychange", front); win.removeEventListener("online", go); stopBack(); };
}
