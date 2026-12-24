// apps/customer/app/order.key.ts — the request key of the order being built on a place's menu (sql/RULES.md: REQUEST KEY
// RULE), kept on the device beside the basket it belongs to (order.logic.ts), as plain TypeScript so a test reads it
// without a browser. Why (review, 2026-12-23): the basket survived a reload but its key lived only in memory, so the same
// basket went out again under a new key. Example: Sara taps Place order in a weak spot, sees no answer and reloads; her
// order had reached the place, and the second tap put the same four dishes on a second order.

// the store is asked for inside the try: a browser that blocks storage throws on reading `sessionStorage` itself
type Store = () => Pick<Storage, "getItem" | "setItem">;
const at = (slug: string) => `fasolya:order-key:${slug}`;

/** The key of the order being built at this place: the one kept on the device, else a new one, kept. A device that keeps
 *  nothing (private mode) gets a key that lasts until the page is left, as before. */
export function orderKey(store: Store, slug: string, fresh: () => string): string {
  try {
    const kept = store().getItem(at(slug));
    if (kept) return kept;
  } catch { /* private */ }
  return nextOrderKey(store, slug, fresh);
}

/** A new key for the next order at this place, once this one was sent (or was found already sent). */
export function nextOrderKey(store: Store, slug: string, fresh: () => string): string {
  const key = fresh();
  try { store().setItem(at(slug), key); } catch { /* full or private */ }
  return key;
}
