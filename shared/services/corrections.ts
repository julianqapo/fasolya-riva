// shared/services/corrections.ts — what the Corrections page needs from the database: the closed bills (reservation, read
// through list_closed_bills) and the corrections of a closed bill (permission corrections): money back for a complaint
// correct_transaction). A bill's items and money rows come from the Bills service (bills.bill). Overpaid reservations
// (late online bill/debt payments on reservation_transaction, type = 'overpayment') come through list_overpaid_bills
// and refund_overpayment (0424). The page knows only this interface.
import type { Handed, PaymentMethod } from "./bills.ts";
import type { OrderType } from "./online-orders.ts";

/** A closed bill: when it closed, where (a table, or takeaway), and its total after discounts (base currency). */
export type ClosedBill = { id: number; closedAt: Date; orderType: OrderType; placeNumber: number | null; finalTotal: number };
export type ClosedPeriod = "today" | "7_days" | "30_days";
export type ClosedSort = "bill" | "closed" | "where" | "total";
/** `number`: a bill's number typed (it finds that bill in any period), or null for every bill of the period. */
export type ClosedQuery = { period: ClosedPeriod; number: number | null; sort: ClosedSort; descending: boolean; offset: number };
export type ClosedPage = { rows: ClosedBill[]; total: number };
/** Whose tab money back comes off first, and how much (SEVERAL ON THE TAB RULE, 0253), in the order given: without an amount, as
 *  much as they still owe on the bill of what is left, after the parts typed. Base currency. A list (even empty: nobody's tab)
 *  instead of null, which takes it off everyone on the tab, the first put on it first. */
export type TabPart = { idCustomer: number; amount?: number };
/** Optional currency, change, and settlement overrides for fixing a payment (0447). */
export type PaymentFixEdit = {
  /** New payment currency (null/omitted keeps the row's own currency). */
  paymentIdCurrency?: number | null;
  /** New cash change amount in another currency (0 drops all change rows; null/omitted keeps existing change rows). */
  changeAmount?: number | null;
  /** Currency of the new change when changeAmount > 0 (must differ from the payment's currency). */
  changeIdCurrency?: number | null;
  /** How a gap on a closed bill is settled when net base value changes (null = no gap). */
  settleWay?: "write_off" | PaymentMethod | null;
};
/** A reservation with an unreturned overpayment balance on reservation_transaction (type = 'overpayment', 0424). */
export type OverpaidBill = { idBill: number; overpaid: number; idCurrency: number; orderType: OrderType;
  placeNumber: number | null; paidAt: Date; note: string | null };

export interface CorrectionsDb {
  /** One page of closed bills, sorted and counted by the database (list_closed_bills, TABLE READ RULE). Errors: NO_PERMISSION. */
  page(q: ClosedQuery): Promise<ClosedPage>;
  /** Money back on a closed bill, nothing coming back (base currency): off the tabs first (`tab`), then what was forgiven,
   *  the rest by `way`. Errors: NOTE_REQUIRED, INVALID_VALUE (more than the bill; more off the tabs than goes back),
   *  INSUFFICIENT_FUNDS (cash: the drawer has less), REFUND_MORE_THAN_PAID (more money than came in on the bill), NOT_FOUND
   *  (a person not on its tab), BILL_CHANGED (more than they still owe), CUSTOMER_REMOVED. The money goes back in `idCurrency`,
   *  any active currency (REFUND CURRENCY RULE, 0276), INSUFFICIENT_FUNDS when its drawer has too little cash. */
  refund(requestKey: string, idBill: number, amount: number, way: PaymentMethod, idCurrency: number, note: string, tab?: TabPart[] | null): Promise<Handed | null>;
  /** Items back: each line and how many units of it. `backToStock`: they can be sold again (else recorded as damaged).
   *  Errors: NOTE_REQUIRED, INVALID_VALUE (more units than the line had), INSUFFICIENT_FUNDS, and those of refund. */
  returnItems(requestKey: string, idBill: number, items: { idLine: number; quantity: number }[], backToStock: boolean, way: PaymentMethod,
    idCurrency: number, note: string, tab?: TabPart[] | null): Promise<Handed | null>;
  /** A payment saved wrong: the right method, currency, amount and (for cash) change given back (0447). A gap is settled
   *  in the same call: paid short is written off, paid above goes back by `method` (off the tabs first, `tab`). Errors:
   *  NOTE_REQUIRED, NEGATIVE_VALUE, INVALID_VALUE (nothing changes, same-currency change, or change >= payment),
   *  ALREADY_CANCELLED, NO_PERMISSION (a write-off needs corrections), INSUFFICIENT_FUNDS, CHANGE_NEEDS_CASH,
   *  CURRENCY_INACTIVE (the payment's or change's currency is turned off: turn it on again, 0260, 0447), and those of refund.
   *  `todaysRate`: the payment was saved while the owner's rate was mistyped: it is counted again at today's rate, and the
   *  database settles the gap that makes (short: written off; extra: back by `method`). INVALID_VALUE when today's rate is
   *  the one it already has (WRONG RATE CORRECTION RULE, 0274). `idCurrency`: the currency money going back is handed over
   *  in; every correction answers what was handed back, or null (REFUND CURRENCY RULE, 0276). */
  fixPayment(requestKey: string, idMoney: number, method: PaymentMethod, amount: number, oldAmount: number, idCurrency: number, note: string,
    tab?: TabPart[] | null, todaysRate?: boolean, edit?: PaymentFixEdit): Promise<Handed | null>;
  /** Reservations with an unreturned overpayment balance on reservation_transaction, newest first (list_overpaid_bills, 0424). */
  overpaidBills(): Promise<OverpaidBill[]>;
  /** Returns an overpayment recorded on a reservation (refund_overpayment, 0424), writing a negative 'overpayment' row on
   *  reservation_transaction even when the reservation is closed. Cash lowers the drawer; card/transfer leaves it unchanged. */
  refundOverpayment(requestKey: string, idBill: number, amount: number, way: PaymentMethod, idCurrency: number, note: string): Promise<Handed | null>;
}
