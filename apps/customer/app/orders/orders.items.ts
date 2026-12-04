// apps/customer/app/orders/orders.items.ts — which orders the Orders page shows, and at which step: plain TypeScript, so
// it is tested without the browser (orders.test.ts).
import type { Line, MyOrders, OrderType, PlaceRef } from "../../../../shared/services/customer.ts";

/** One order as the page shows it. key: the same from the moment it is sent until it is done (its order group), so the order a
 *  customer has open stays the one open when the place approves it. step: 0 Sent, 1 Approved, 2 Preparing, 3 Ready (or on its way), 4 Done. */
export type OrderItem = { key: string; place: PlaceRef | null; type: OrderType; step: number; ended: "rejected" | "expired" | "cancelled" | null;
  reason: string | null; lines: Line[]; total: number; createdAt: string; cancel: { idBusiness: number; group: string } | null;
  restore: { idBusiness: number; group: string } | null; shipping: boolean };

const STEP = { preparing: 2, done: 3, shipping: 3, delivered: 4, picked_up: 4, cancelled: 4 } as const;
const DAY = 24 * 3600 * 1000;

/** The orders to show: waiting ones (and ones refused in the last day), and approved takeaways and deliveries not done. */
export function itemsOf(m: MyOrders, now = Date.now()): OrderItem[] {
  const place = (id: number) => m.places.find((p) => p.id === id) ?? null;
  const sum = (ls: Line[]) => ls.reduce((a, l) => a + l.quantity * l.price, 0);
  // an approved order whose waiting row still says "pending" (a hybrid shop's approval reaches the two tables one after the other)
  // shows once, as approved; one refused in part shows twice: what was approved, and what was not
  // an order cancelled after it was accepted, and sent again by the customer, was accepted before: what counts is the newest. While
  // it waits again, the cancelled one is not shown. Why: Sara sent her pizza again and her phone still said "Cancelled".
  const waits = new Set(m.waiting.filter((w) => w.status === "pending").map((w) => w.group));
  const newest = new Map<string, number>();
  for (const t of m.tracking) if (t.group && !(t.status === "cancelled" && waits.has(t.group))) newest.set(t.group, Math.max(newest.get(t.group) ?? 0, t.id));
  const tracking = m.tracking.filter((t) => !t.group || newest.get(t.group) === t.id);
  const approved = new Set(newest.keys());
  const waiting = m.waiting.filter((w) => !w.isGiftWish && !(w.status === "pending" && approved.has(w.group)) && (w.status === "pending" || (w.status !== "approved" && now - Date.parse(w.createdAt) < DAY)))
    .map<OrderItem>((w) => ({ key: `${approved.has(w.group) ? "r" : "w"}${w.group}`, place: place(w.idBusiness), type: w.type, step: 0,
      ended: w.status === "pending" ? null : (w.status as OrderItem["ended"]), reason: w.rejectedReason, lines: w.lines, total: sum(w.lines),
      createdAt: w.createdAt, cancel: w.status === "pending" ? { idBusiness: w.idBusiness, group: w.group } : null,
      restore: w.status === "cancelled" ? { idBusiness: w.idBusiness, group: w.group } : null, shipping: false }));
  const tracked = tracking.filter((t) => STEP[t.status] < 4 || (t.status === "cancelled" && now - Date.parse(t.createdAt) < DAY))
    .map<OrderItem>((t) => ({ key: t.group ? `w${t.group}` : `t${t.id}`, place: place(t.idBusiness), type: t.type, step: STEP[t.status],
      ended: t.status === "cancelled" ? "cancelled" : null, reason: null, lines: t.lines, total: t.total || sum(t.lines), createdAt: t.createdAt,
      cancel: null, restore: null, shipping: t.status === "shipping" }));
  return [...waiting, ...tracked].sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
}

/** The order to show beside the list: the chosen one, or the newest while none was chosen. A chosen order that is gone (done, or
 *  a day old) is null, never another order. Why: Sara had her takeaway open and tapped Cancel as the place approved it; the
 *  page had moved to her other order, and that one was cancelled. */
export function pick(items: OrderItem[], chosen: string | null): OrderItem | null {
  return chosen === null ? items[0] ?? null : items.find((i) => i.key === chosen) ?? null;
}
