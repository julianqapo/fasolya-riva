// shared/services/corrections.ts — what the Corrections page needs from the database: the closed bills (reservation, read
// through list_closed_bills) and the corrections of a closed bill (permission corrections): money back for a complaint
// (refund_bill), items back (return_items), and a payment saved wrong (correct_transaction). A bill's items and money rows
// come from the Bills service (bills.bill). Also the online payments that reached no bill (the bill closed first), which staff
// give back (list_late_online_payments, give_back_online_payment, 0303). The page knows only this interface.
import type { Handed, PaymentMethod } from "./bills.ts";
import type { OrderType } from "./online-orders.ts";
import type { PaymentProvider } from "./settings.ts";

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
/** A customer's online payment that reached no bill (the bill had closed), for staff to give back (0303): how much, in which
 *  currency, through which provider, when, and whose bill it was meant for (a table's number or takeaway, the payer's nickname). */
export type LatePayment = { id: number; amount: number; idCurrency: number; provider: PaymentProvider; paidAt: Date;
  idBill: number; orderType: OrderType; placeNumber: number | null; nickname: string | null;
  /** A debt's payment (0321): the debt's customer and their name; it reached no row because the debt was already paid. */
  idDebtCustomer: number | null; debtCustomerName: string | null };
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
  /** A payment saved wrong: the right method and amount (in its own currency). A gap is settled in the same call: paid
   *  short is written off, paid above goes back by `method` (off the tabs first, `tab`). Errors: NOTE_REQUIRED, INVALID_VALUE
   *  (nothing changes), ALREADY_CANCELLED, NO_PERMISSION (a write-off needs corrections), INSUFFICIENT_FUNDS,
   *  CURRENCY_INACTIVE (the payment's currency is turned off: turn it on again, 0260), and those of refund.
   *  `todaysRate`: the payment was saved while the owner's rate was mistyped: it is counted again at today's rate, and the
   *  database settles the gap that makes (short: written off; extra: back by `method`). INVALID_VALUE when today's rate is
   *  the one it already has (WRONG RATE CORRECTION RULE, 0274). `idCurrency`: the currency money going back is handed over
   *  in (the payment's own); every correction answers what was handed back, or null (REFUND CURRENCY RULE, 0276). */
  fixPayment(requestKey: string, idMoney: number, method: PaymentMethod, amount: number, oldAmount: number, idCurrency: number, note: string,
    tab?: TabPart[] | null, todaysRate?: boolean): Promise<Handed | null>;
  /** The online payments on no bill, newest first (list_late_online_payments). Errors: NO_PERMISSION. */
  latePayments(): Promise<LatePayment[]>;
  /** Marks one given back: `fromDrawer` in cash from the drawer (the drawer goes down by its amount), else through the provider's
   *  own app (nothing leaves the drawer). Errors: PAYMENT_ALREADY_GIVEN_BACK, PAYMENT_NOT_LATE (it reached a bill), NOT_FOUND,
   *  INSUFFICIENT_FUNDS (cash: the drawer has less), HYBRID_READ_ONLY (on the cloud address of a business on its shop PC). */
  giveBack(requestKey: string, id: number, fromDrawer: boolean): Promise<void>;
  /** Reservations with an unreturned overpayment balance on reservation_transaction, newest first (list_overpaid_bills, 0424). */
  overpaidBills(): Promise<OverpaidBill[]>;
  /** Returns an overpayment recorded on a reservation (refund_overpayment, 0424), writing a negative 'overpayment' row on
   *  reservation_transaction even when the reservation is closed. Cash lowers the drawer; card/transfer leaves it unchanged. */
  refundOverpayment(requestKey: string, idBill: number, amount: number, way: PaymentMethod, idCurrency: number, note: string): Promise<Handed | null>;
}
