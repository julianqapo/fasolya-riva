// apps/customer/app/order.fresh.ts — the order being built against the menu as it is now (order.logic.ts), as plain
// TypeScript so a test reads it without a browser. The menu on screen can be minutes or hours old (a customer sits at a
// table all evening): before an order goes, the menu is read again and the order is compared with it.

/** What changed for the dishes of the order since the menu on screen was read: the ones no longer on the menu (switched
 *  off, removed, or without a price now) and the ones whose price is another; null when nothing did. Why: a dish switched
 *  off refused the whole order without saying which one, and a price raised meanwhile was billed while the screen still
 *  showed the old total. Example: shawarma shown at 5,000 (product_price.price), raised to 6,000; two ordered showed 10,000
 *  and the bill said 12,000. */
export function menuChanges(order: { id: number; price: number }[], menu: { id: number; price: number; available?: boolean }[]): { gone: number[]; repriced: number[] } | null {
  const now = new Map(menu.filter((d) => d.available !== false).map((d) => [d.id, d.price]));
  const gone = order.filter((d) => !now.has(d.id)).map((d) => d.id);
  const repriced = order.filter((d) => now.has(d.id) && now.get(d.id) !== d.price).map((d) => d.id);
  return gone.length || repriced.length ? { gone, repriced } : null;
}
