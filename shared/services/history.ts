// shared/services/history.ts — what the Reservation history page needs from the database: every closed bill of the business
// (0311: history is closed bills only), filtered, sorted, counted and paged by the database (list_bill_history, TABLE READ RULE, 0308), and who joined
// them with the app, by nickname (list_bill_guests, cloud only, 0309; a hybrid shop PC passes it on). A bill's items and money
// rows come from the Bills service (bills.bill). The page knows only this interface.
import type { OrderType } from "./online-orders.ts";

/** Paid: nobody owes anything on it. Unpaid: a debt still owed on it. */
export type HistoryStatus = "all" | "paid" | "unpaid";
export type HistorySort = "date" | "where" | "total";
/** One bill: when it was opened (and closed), where (a table, or takeaway), its total after discounts and what is still owed on
 *  it (base currency), and the names of the customers with a debt on it (empty for a login that may not read them). */
export type HistoryBill = { id: number; openedAt: Date; closedAt: Date | null; isClosed: boolean; orderType: OrderType;
  placeNumber: number | null; placeCharacters: string | null; finalTotal: number; owed: number; debtors: string[] };
/** The filters: days as "YYYY-MM-DD" in the business's time zone, amounts in the base currency; null = no limit.
 *  `bills`: the bills an app guest named `name` joined (guests().named), or null when the cloud could not be asked. */
export type HistoryQuery = { from: string | null; to: string | null; status: HistoryStatus; amountFrom: number | null; amountTo: number | null;
  idProduct: number | null; name: string | null; bills: number[] | null; sort: HistorySort; descending: boolean; offset: number;
  /** one bill only, the one a customer's History QR code names (0311); null = any */
  bill: number | null };
export type HistoryPage = { rows: HistoryBill[]; total: number };
/** `named`: the bills a guest whose nickname holds the name joined; `guests`: each bill asked for, its guests' nicknames in the
 *  order they joined (null: an account deleted since). */
export type BillGuests = { named: number[]; guests: Map<number, (string | null)[]> };

export interface HistoryDb {
  /** One page of bills (list_bill_history). Errors: NO_PERMISSION, INVALID_VALUE. */
  page(q: HistoryQuery): Promise<HistoryPage>;
  /** Who joined with the app (list_bill_guests): the bills of a nickname (`name`, or null) and the guests of `ids` (at most 50).
   *  Errors: NO_PERMISSION, INVALID_VALUE; on a hybrid shop PC with no internet CLOUD_UNREACHABLE (the page then shows the bills
   *  without them). */
  guests(name: string | null, ids: number[]): Promise<BillGuests>;
}
