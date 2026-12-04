// apps/customer/app/alerts.keep.ts — two small things behind the bell (alerts.logic.ts), on their own so they are tested without a
// browser (alerts.keep.test.ts): what it showed last, kept for its own customer only, and a live connection that is never left open.

let last: { who: string | null; items: unknown[] } = { who: null, items: [] };
/** What this customer's bell showed last, while the app stays open: every page builds its own bell, which shows this until it has
 *  read again. Anyone else starts empty. Example: Lana logged out and her brother logged in on the same phone; his bell opened
 *  with her debt, its place and its amount. */
export const kept = <T,>(who: string | null): T[] => (who !== null && last.who === who ? last.items as T[] : []);
export const keep = (who: string | null, items: unknown[]) => { last = { who, items }; };

/** Opens something once an answer is there (a live connection, once the table is known) and returns what closes it. Closed before
 *  the answer came: it is never opened. Example: a guest taps through four pages on slow Wi-Fi; each page's answer came after
 *  they had left it, and each left a connection open that read everything again on every chat change. */
export function openOnce<T>(answer: Promise<T>, open: (t: T) => (() => void) | void): () => void {
  let live = true, close: (() => void) | void;
  answer.then((t) => { if (live) close = open(t); }, () => {});
  return () => { live = false; close?.(); };
}
