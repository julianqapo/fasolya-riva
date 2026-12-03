// apps/customer/app/orders/orders.items.ts — which orders the Orders page shows, and at which step: plain TypeScript, so
// it is tested without the browser (orders.test.ts).
import type { Line, MyOrders, OrderType, PlaceRef } from "../../../../shared/services/customer.ts";

/** One order as the page shows it. step: 0 Sent, 1 Approved, 2 Preparing, 3 Ready (or on its way), 4 Done. */
export type OrderItem = { key: string; place: PlaceRef | null; type: OrderType; step: number; ended: "rejected" | "expired" | "cancelled" | null;
  reason: string | null; lines: Line[]; total: number; createdAt: string; cancel: { idBusiness: number; group: string } | null;
  restore: { idBusiness: number; group: string } | null; shipping: boolean };

const STEP = { preparing: 2, done: 3, shipping: 3, delivered: 4, picked_up: 4, cancelled: 4 } as const;
const DAY = 24 * 3600 * 1000;

/** The orders to show: waiting ones (and ones refused in the last day), and approved takeaways and deliveries not done. */
export function itemsOf(m: MyOrders, now = Date.now()): OrderItem[] {
  const place = (id: number) => m.places.find((p) => p.id === id) ?? null;
  const sum = (ls: Line[]) => ls.reduce((a, l) => a + l.quantity * l.price, 0);
  const waiting = m.waiting.filter((w) => !w.isGiftWish && (w.status === "pending" || (w.status !== "approved" && now - Date.parse(w.createdAt) < DAY)))
    .map<OrderItem>((w) => ({ key: `w${w.group}`, place: place(w.idBusiness), type: w.type, step: 0,
      ended: w.status === "pending" ? null : (w.status as OrderItem["ended"]), reason: w.rejectedReason, lines: w.lines, total: sum(w.lines),
      createdAt: w.createdAt, cancel: w.status === "pending" ? { idBusiness: w.idBusiness, group: w.group } : null,
      restore: w.status === "cancelled" ? { idBusiness: w.idBusiness, group: w.group } : null, shipping: false }));
  const tracked = m.tracking.filter((t) => STEP[t.status] < 4 || (t.status === "cancelled" && now - Date.parse(t.createdAt) < DAY))
    .map<OrderItem>((t) => ({ key: `t${t.id}`, place: place(t.idBusiness), type: t.type, step: STEP[t.status],
      ended: t.status === "cancelled" ? "cancelled" : null, reason: null, lines: t.lines, total: t.total || sum(t.lines), createdAt: t.createdAt,
      cancel: null, restore: null, shipping: t.status === "shipping" }));
  return [...waiting, ...tracked].sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt));
}

