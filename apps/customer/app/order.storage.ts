// apps/customer/app/order.storage.ts — clears per-account order state kept in sessionStorage (baskets, dish notes,
// chosen order kind, and checkout request keys) when a customer logs out or deletes their account so the next person
// on a shared phone never inherits them.
const PREFIXES = ["fasolya:basket:", "fasolya:notes:", "fasolya:kind:", "fasolya:order-key:"];

export function clearOrderStorage(store: Pick<Storage, "length" | "key" | "removeItem"> | null = typeof sessionStorage === "undefined" ? null : sessionStorage) {
  if (!store) return;
  try {
    const doomed: string[] = [];
    for (let i = 0; i < store.length; i++) {
      const k = store.key(i);
      if (k && PREFIXES.some((p) => k.startsWith(p))) doomed.push(k);
    }
    for (const k of doomed) store.removeItem(k);
  } catch { /* private or blocked storage */ }
}
