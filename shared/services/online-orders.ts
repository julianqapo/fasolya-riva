// shared/services/online-orders.ts — what the Online orders page needs from the database: the app orders waiting for
// staff, and approving or rejecting one (sql/tables/reservation_order_pending.sql; sql/rpc/approve_online_order_cloud.sql).
// The page knows only this interface; services.container.ts gives it the Supabase one.

/** How the bill reaches the customer (ORDER TYPE RULE): at the table, picked up, or delivered. */
export type OrderType = "on_site" | "takeaway" | "delivery";

import type { LocalText } from "./text.ts";

/** One line of a waiting order, at the price the customer was shown (SHOWN PRICE RULE), in the base currency;
 *  the product's name in the business's languages. */
export type WaitingLine = { id: number; product: LocalText; quantity: number; priceShown: number; note: string | null };

/** One checkout, waiting for staff (one order_group). Phone and address only for a delivery; table only at a table.
 *  A gift (GIFT WISH RULE) is the wish of the customer at `table`, gifted by `gift.from`: it is billed to the giver's bill. */
export type WaitingOrder = {
  orderGroup: string;
  orderType: OrderType;
  customerName: string;
  phone: string | null;
  address: string | null;
  table: string | null;
  idBill: number | null;      // the bill it goes on at the table, if any: staff find it by number when it has no table
  createdAt: Date;
  expiresAt: Date | null;     // 30 minutes after it was sent, then the cloud expires it (WAITING ORDER TIMEOUT RULE);
                              // null for a gift, which waits until a bill closes (GIFT WISH RULE)
  gift: { from: string; fromTable: string | null; fromBill: number } | null;   // who gave it, their table and bill; null for a normal order
  lines: WaitingLine[];
};

export type WaitingOrders = { currency: { code: string }; orders: WaitingOrder[] };

/** A line staff unticked, with the reason the customer will see (NOTE_REQUIRED without one). */
export type RejectedLine = { id: number; reason: string };

/** A step of an approved takeaway or delivery order (order_status): preparing (set by the approval), ready ('done'), on
 *  the way ('shipping', delivery only), then delivered or picked up; 'cancelled' only through cancelOrder. */
export type OrderStep = "preparing" | "done" | "shipping" | "delivered" | "picked_up";
/** An approved order still on its way: its bill, type, step and when that step began, the customer's name (null when not
 *  readable), the delivery phone and address, the bill's total and what was paid (base currency). */
export type ApprovedOrder = { id: number; idBill: number; orderType: "takeaway" | "delivery"; step: "preparing" | "done" | "shipping"; since: Date;
  customer: string | null; phone: string | null; address: string | null; total: number; paid: number };
export type ApprovedSort = "bill" | "type" | "step" | "total";
export type ApprovedQuery = { sort: ApprovedSort; descending: boolean; offset: number };
export type ApprovedPage = { rows: ApprovedOrder[]; total: number };
/** A hybrid shop's app dish the cloud approved that the shop PC's database then refused to put on a bill (APPROVAL CHECK; the
 *  table paid in the second between): staff add it by hand or call the customer. The dish, how many, the table's bill it was
 *  meant for and its table (null: a bill of its own, takeaway or delivery). */
export type OrderConflict = { idPending: number; idBill: number | null; product: LocalText; quantity: number; orderType: OrderType;
  place: number | null };
/** The next step staff tap: preparing → ready; ready → on the way (delivery) or picked up (takeaway); on the way → delivered. */
export function nextStep(o: Pick<ApprovedOrder, "step" | "orderType">): OrderStep {
  return o.step === "preparing" ? "done" : o.step === "done" ? (o.orderType === "delivery" ? "shipping" : "picked_up") : "delivered";
}

export interface OnlineOrdersDb {
  /** The orders still waiting, oldest first. */
  listWaiting(): Promise<WaitingOrders>;
  /** Approves the order in one go (approve_online_order_cloud): the ticked lines go on one new bill, the unticked ones are
   *  rejected with their reasons. Every line unticked = the whole order is rejected and no bill is made.
   *  Errors: ORDER_NOT_PENDING (already answered, cancelled by the customer, or expired), PRICE_CHANGED (reject it so the
   *  customer orders again), NOTE_REQUIRED, NO_PERMISSION, SUBSCRIPTION_EXPIRED, PRODUCT_UNAVAILABLE, INSUFFICIENT_STOCK. */
  approve(orderGroup: string, rejected: RejectedLine[]): Promise<{ idReservation: number | null }>;
  /** One page of the approved orders still on their way, sorted and counted by the database (list_app_orders, TABLE READ
   *  RULE). Errors: NO_PERMISSION. */
  approved(q: ApprovedQuery): Promise<ApprovedPage>;
  /** Moves an approved order to its next step (set_order_status). Errors: STATUS_ALREADY_CHANGED (another tablet moved it),
   *  STATUS_NOT_ALLOWED, NOT_FOUND, NO_PERMISSION. */
  setStep(id: number, step: OrderStep): Promise<void>;
  /** Cancels an approved order (cancel_online_order): every line comes off its bill (stock back, or wasted), the customer
   *  sees the reason. Errors: REFUND_FIRST (something was paid), STATUS_ALREADY_CHANGED (on the way already), ALREADY_CANCELLED
   *  (another tablet cancelled it), NOTE_REQUIRED, REQUEST_KEY_REUSED. The same key again ("Try again" after a lost reply)
   *  returns the first result (0251). */
  cancelOrder(requestKey: string, id: number, reason: string, wasted: boolean): Promise<void>;
  /** On a hybrid shop's PC: app dishes the cloud approved that its database then refused to put on a bill (the PC's APPROVAL
   *  CHECK, shop-pc/server/src/cloud/orders.ts). null on the cloud, where an approval is one transaction and this cannot happen.
   *  Errors: NO_PERMISSION, OFFLINE. */
  conflicts(): Promise<OrderConflict[] | null>;
  /** Calls onChange when a waiting order arrives, is cancelled or expires (Realtime); returns the way to stop. */
  watch(onChange: () => void): () => void;
  /** Calls onChange when an approved order's tracking step or bill changes (Realtime); returns the way to stop. */
  watchApproved(onChange: () => void): () => void;
}
