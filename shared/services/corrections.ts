// shared/services/corrections.ts — what the Corrections page needs from the database: the closed bills (reservation, read
// through list_closed_bills) and the corrections of a closed bill (permission corrections): money back for a complaint
// (refund_bill), items back (return_items), and a payment saved wrong (correct_transaction). A bill's items and money rows
// come from the Bills service (bills.bill). The page knows only this interface.
import type { PaymentMethod } from "./bills.ts";
import type { OrderType } from "./online-orders.ts";

/** A closed bill: when it closed, where (a table, or takeaway), and its total after discounts (base currency). */
export type ClosedBill = { id: number; closedAt: Date; orderType: OrderType; placeNumber: number | null; finalTotal: number };
export type ClosedPeriod = "today" | "7_days" | "30_days";
export type ClosedSort = "bill" | "closed" | "where" | "total";
/** `number`: a bill's number typed (it finds that bill in any period), or null for every bill of the period. */
export type ClosedQuery = { period: ClosedPeriod; number: number | null; sort: ClosedSort; descending: boolean; offset: number };
export type ClosedPage = { rows: ClosedBill[]; total: number };

/** The page list_closed_bills answers, from every closed bill of the period: for the pretend service and its tests. */
export function closedPage(all: ClosedBill[], q: ClosedQuery): ClosedPage {
  const shown = q.number === null ? all : all.filter((b) => b.id === q.number);
  const key = (b: ClosedBill) => ({ bill: b.id, closed: b.closedAt.getTime(), where: b.placeNumber ?? 0, total: b.finalTotal })[q.sort];
  const sorted = [...shown].sort((a, b) => { const c = key(a) - key(b) || a.id - b.id; return q.descending ? -c : c; });
  return { rows: sorted.slice(q.offset, q.offset + 50), total: shown.length };
}

export interface CorrectionsDb {
  /** One page of closed bills, sorted and counted by the database (list_closed_bills, TABLE READ RULE). Errors: NO_PERMISSION. */
  page(q: ClosedQuery): Promise<ClosedPage>;
  /** Money back on a closed bill, nothing coming back (base currency). Errors: NOTE_REQUIRED, INVALID_VALUE (more than the
   *  bill), INSUFFICIENT_FUNDS (cash: the drawer has less). */
  refund(requestKey: string, idBill: number, amount: number, way: PaymentMethod, note: string): Promise<void>;
  /** Items back: each line and how many units of it. `backToStock`: they can be sold again (else recorded as damaged).
   *  Errors: NOTE_REQUIRED, INVALID_VALUE (more units than the line had), INSUFFICIENT_FUNDS. */
  returnItems(requestKey: string, idBill: number, items: { idLine: number; quantity: number }[], backToStock: boolean, way: PaymentMethod, note: string): Promise<void>;
  /** A payment saved wrong: the right method and amount (in its own currency). A gap is settled in the same call: paid
   *  short is written off, paid above goes back by `method`. Errors: NOTE_REQUIRED, INVALID_VALUE (nothing changes),
   *  ALREADY_CANCELLED, NO_PERMISSION (a write-off needs write_off_bill), INSUFFICIENT_FUNDS. */
  fixPayment(requestKey: string, idMoney: number, method: PaymentMethod, amount: number, oldAmount: number, note: string): Promise<void>;
}
