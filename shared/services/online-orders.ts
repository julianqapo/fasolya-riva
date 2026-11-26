// shared/services/online-orders.ts — what the Online orders page needs from the database: the app orders waiting for
// staff, and approving or rejecting one (sql/tables/reservation_order_pending.sql; sql/rpc/approve_online_order_cloud.sql).
// The page knows only this interface; services.container.ts picks the real one (Supabase) or the pretend one (mock).

/** How the bill reaches the customer (ORDER TYPE RULE): at the table, picked up, or delivered. */
export type OrderType = "on_site" | "takeaway" | "delivery";

import type { LocalText } from "./text.ts";

/** One line of a waiting order, at the price the customer was shown (SHOWN PRICE RULE), in the currency's smallest unit;
 *  the product's name in the business's languages. */
export type WaitingLine = { id: number; product: LocalText; quantity: number; priceShown: number; note: string | null };

/** One checkout, waiting for staff (one order_group). Phone and address only for a delivery; table only at a table. */
export type WaitingOrder = {
  orderGroup: string;
  orderType: OrderType;
  customerName: string;
  phone: string | null;
  address: string | null;
  table: string | null;
  createdAt: Date;
  expiresAt: Date;            // 30 minutes after it was sent, then the cloud expires it (WAITING ORDER TIMEOUT RULE)
  lines: WaitingLine[];
};

export type WaitingOrders = { currency: { code: string; decimals: number }; orders: WaitingOrder[] };

/** A line staff unticked, with the reason the customer will see (NOTE_REQUIRED without one). */
export type RejectedLine = { id: number; reason: string };

export interface OnlineOrdersDb {
  /** The orders still waiting, oldest first. */
  listWaiting(): Promise<WaitingOrders>;
  /** Approves the order in one go (approve_online_order_cloud): the ticked lines go on one new bill, the unticked ones are
   *  rejected with their reasons. Every line unticked = the whole order is rejected and no bill is made.
   *  Errors: ORDER_NOT_PENDING (already answered, cancelled by the customer, or expired), PRICE_CHANGED (reject it so the
   *  customer orders again), NOTE_REQUIRED, NO_PERMISSION, SUBSCRIPTION_EXPIRED, PRODUCT_UNAVAILABLE, INSUFFICIENT_STOCK. */
  approve(orderGroup: string, rejected: RejectedLine[]): Promise<{ idReservation: number | null }>;
  /** Calls onChange when a waiting order arrives, is cancelled or expires (Realtime); returns the way to stop. */
  watch(onChange: () => void): () => void;
}
