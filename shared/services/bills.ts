// shared/services/bills.ts — what the Floor, Bill and Kitchen pages need from the database: the places (tables) and their
// open bills (place, reservation), a bill with its items, discount and money (reservation_order, reservation_discount,
// reservation_transaction), the kitchen's items still to cook, and the functions that change them (create_place,
// update_place, open_bill, send_order, cancel_order_line, set_discount, remove_discount, record_payment,
// cancel_transaction, close_bill, set_line_done). Money is a plain number in its currency (MONEY IS A NUMBER RULE). The page knows only this
// interface; services.container.ts gives it the Supabase one.
import type { LocalText } from "./text.ts";
import type { OrderType } from "./online-orders.ts";

export type PaymentMethod = "cash" | "card" | "transfer";
export type Currency = { id: number; code: string; symbol: string; isBase: boolean };

/** A table, room or counter spot. `available` false: closed for repair (not_available). */
export type Place = { id: number; number: number; label: string | null; available: boolean };

/** A bill still open, as the floor shows it. Totals in the base currency. `billRequestedAt`: when someone asked for the
 *  bill ("Wants bill"), null when nobody did. */
export type OpenBill = { id: number; idPlace: number | null; orderType: OrderType; finalTotal: number; paid: number; createdAt: Date;
  billRequestedAt: Date | null };

/** A table's next booking still waiting (status pending) from now until the end of today: "Reserved 21:00". */
export type PlaceBooking = { idPlace: number; at: Date; people: number | null };

export type FloorData = { base: Currency; places: Place[]; bills: OpenBill[]; bookings: PlaceBooking[] };

/** One item on a bill (its parent line), at the price it was sold at (LINE PRICE RULE). `total` sums the per-batch
 *  rounded subtotals (matching reservation.total and printed receipts when split across batches). */
export type BillLine = { id: number; idProduct: number; name: LocalText; quantity: number; price: number; total: number; note: string | null;
  isDone: boolean; createdAt: Date };

/** One money row of a bill: a payment, a debt, a write-off, a refund, a tip… `cancelled`: a reversal row undid it.
 *  `base`: the amount in the base currency; `rate`: exact decimal exchange rate saved on the row (exchange_rate::text);
 *  `customer`: whose tab a debt, a debt paid back or a debt forgiven is on. */
export type BillMoney = { id: number; type: string; method: PaymentMethod | null; amount: number; currency: Currency;
  isChange: boolean; isReversal: boolean; cancelled: boolean; createdAt: Date; base: number; customer: { id: number; name: string } | null;
  note?: string | null; idPayment?: number | null; rate?: string };

export type Discount = { type: "amount" | "percent"; value: number };

/** `openedAt` when the bill was opened; `waiter` who put its first dish on it (a staff login's name, or the owner), null
 *  while it has none (the Floor's details column, as designed in parked/apple-design/). */
export type BillDetail = {
  id: number; place: Place | null; orderType: OrderType; isClosed: boolean; openedAt: Date; billRequestedAt: Date | null;
  /** The bill's join code, shown only inside its QR (HOW A CUSTOMER JOINS A BILL, sql/tables/join_table.sql). */
  joinToken: string;
  waiter: { name: string | null; isOwner: boolean } | null;
  total: number; finalTotal: number; paid: number;     // base currency: before and after the discount, and paid so far
  discount: Discount | null; lines: BillLine[]; money: BillMoney[]; currencies: Currency[]; base: Currency;
  /** The owner's rate of each other currency: how many base units one unit is (1 USD = 1,310 IQD → 1310). A currency
   *  with no rate set is missing. The Close window shows a payment's extra in the base currency with it (0229). Exact decimal
   *  text (read as `rate::text`), so toBase rounds as the database does: a JSON number loses digits past about 16. */
  rates: Record<number, string>;
};

/** An item the kitchen still has to cook. */
/** A bill with no table is shown as takeaway on every page (Floor, Kitchen, Bill, Corrections), whatever its order type:
 *  a table bill without a table (a seat joined by a shared link) reads "Takeaway 1161", never "Table 0" (owner,
 *  2026-12-01: "takeaway everywhere"). Before, the Floor showed it as takeaway and the Kitchen as a table bill. */
export const isTakeaway = (b: { placeNumber: number | null }) => b.placeNumber === null;

/** `idMenu`: the dish's menu section (Grill, Bar…), for a kitchen screen that shows only its own sections. */
export type KitchenLine = { id: number; idBill: number; placeNumber: number | null; orderType: OrderType; name: LocalText;
  quantity: number; note: string | null; createdAt: Date; idMenu: number | null };

/** What the waiter sends (SEND ORDER RULE): the product, how many, a note. Never a price (MINIMUM INPUT RULE). */
export type SendLine = { idProduct: number; quantity: number; note?: string };

/** Money handed over: the amount and its currency and method; change given back (cash only), in `changeIdCurrency`
 *  (the payment's own currency when not given); `keepChange`: the rest of what was handed over, beyond what is left and the
 *  change, is a tip (TIP RULE, 0229: "give 2,000 back, keep the rest"); `payFor`: the share of the bill this
 *  money pays, in the base currency, when the rest goes on a debt, a write-off or another payer (0232; with all the change
 *  back too, 0281, so change in another currency counts against the share), else all that the screen shows is left; empty =
 *  all that is left. More than is left now answers BILL_CHANGED (a payment was saved meanwhile). The Bill page always sends it
 *  with money for the bill, both `pay` (2026-12-23) and `close` (0412). Why: 50,000 taken on a screen that missed a 20,000
 *  payment was saved whole or turned the extra into a tip. */
export type Payment = { amount: number; idCurrency: number; method: PaymentMethod; change: number; changeIdCurrency?: number; keepChange?: boolean;
  payFor?: number };

/** One person's part of a bill on their tab when it closes (SEVERAL ON THE TAB RULE, 0253): a customer without the app, or a
 *  guest with the app through the request they confirmed for exactly this amount (DEBT CONFIRMED FIRST RULE), with their full
 *  name when the account's name is already another customer's (CUSTOMER NAME RULE). Base currency. */
export type DebtPart = { idCustomer: number; amount: number } | { debtRequest: number; amount: number; name?: string };

/** Money handed back to a customer, in the currency staff chose (REFUND CURRENCY RULE, 0276): what the screen tells them
 *  to give. Example: 5,000 IQD back in dollars at 1,310 is $3.82. */
export type Handed = { amount: number; idCurrency: number };

/** How close_bill settles what is still open: nothing left (an overpaid bill gives the extra back by `refundMethod`, cash
 *  when not given, in `refundIdCurrency`, REFUND CURRENCY RULE), a payment, a debt on a customer, a write-off, or 'split':
 *  parts on the tabs of the people at the table and part written off, together exactly what is left (0229, 0253). */
export type Settle = { way: "none"; refundMethod?: PaymentMethod; refundIdCurrency: number } | ({ way: "payment" } & Payment) | { way: "debt"; idCustomer: number }
  | { way: "write_off"; note: string }
  | { way: "split"; debts: DebtPart[]; writeOff: number; note: string };

/** A debt asked of a customer with the app who sits at the bill (DEBT CONFIRMED FIRST RULE, 0235): their nickname, never a
 *  phone or an email; the name and the phone they shared only once they confirmed. */
export type DebtRequest = { id: number; idJoin: number; nickname: string | null; amount: number; status: "pending" | "confirmed" | "denied";
  name: string | null; phone: string | null; askedAt: string; answeredAt: string | null };
/** The guests with the app seated at a bill (by nickname, in the order they joined) and the debts asked of them. */
export type BillDebts = { people: { idJoin: number; nickname: string | null }[]; requests: DebtRequest[] };

export interface BillsDb {
  floor(): Promise<FloorData>;
  /** Errors: PLACE_NUMBER_TAKEN, INVALID_VALUE, NO_PERMISSION. */
  addPlace(requestKey: string, number: number, label: string | null): Promise<number>;
  /** Errors: PLACE_TAKEN (closing or removing a table with an open bill), PLACE_NUMBER_TAKEN, INVALID_VALUE, NOT_FOUND. */
  updatePlace(place: Place, next: { number: number; label: string | null; available: boolean; removed: boolean }): Promise<void>;
  /** "Wants bill" on or off (set_bill_request). Errors: BILL_CLOSED, NOT_FOUND. */
  requestBill(idBill: number, requested: boolean): Promise<void>;
  /** The bills printer prints this bill again: the bill while it is open, the receipt once it is paid (print_bill_again,
   *  sql/RULES.md: BILL PRINT RULE). Errors: NO_BILL_PRINTER (no printer prints bills), NOT_FOUND. */
  printBill(idBill: number): Promise<"bill" | "receipt">;
  /** The bill moves to another free table (move_bill). Errors: PLACE_TAKEN, PLACE_UNAVAILABLE, BILL_CLOSED, NOT_FOUND,
   *  ORDER_TYPE_NOT_ALLOWED. */
  moveBill(idBill: number, idPlace: number): Promise<void>;
  /** The place's open bill, or a new one (two waiters land on one bill). Errors: PLACE_UNAVAILABLE, NOT_FOUND. */
  openBill(requestKey: string, idPlace: number | null, type: "on_site" | "takeaway"): Promise<number>;
  bill(id: number): Promise<BillDetail>;
  /** Errors: BILL_CLOSED, PRODUCT_UNAVAILABLE, PRICE_MISSING, INSUFFICIENT_STOCK, INVALID_VALUE. */
  send(requestKey: string, idBill: number, lines: SendLine[]): Promise<void>;
  /** wasted: opened or cooked (stays out of stock). Errors: LINE_ALREADY_CANCELLED, BILL_CLOSED, NO_PERMISSION,
   *  REQUEST_KEY_REUSED. The same key again ("Try again" after a lost reply) returns the first result instead of
   *  LINE_ALREADY_CANCELLED (0251). */
  cancelLine(requestKey: string, idLine: number, wasted: boolean): Promise<void>;
  /** Errors: NEGATIVE_VALUE, INVALID_VALUE (a percent above 100), BILL_CLOSED, NO_PERMISSION. */
  setDiscount(idBill: number, discount: Discount): Promise<void>;
  /** Errors: NOT_FOUND (no discount), BILL_CLOSED, NO_PERMISSION, REQUEST_KEY_REUSED. The same key again returns the first
   *  result instead of "no discount" (0251). */
  removeDiscount(requestKey: string, idBill: number): Promise<void>;
  /** Errors: NEGATIVE_VALUE, CHANGE_NEEDS_CASH, INVALID_VALUE (also: change out of a tip with nothing left), BILL_CLOSED,
   *  BILL_CHANGED (payFor more than is left now), RATE_MISSING, NO_PERMISSION. */
  pay(requestKey: string, idBill: number, payment: Payment): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, CHANGE_LINKED, BILL_CLOSED, NO_PERMISSION, REQUEST_KEY_REUSED. The same
   *  key again ("Try again" after a lost reply) returns the first result instead of ALREADY_CANCELLED (0231). */
  cancelMoney(requestKey: string, id: number, note: string): Promise<void>;
  /** Errors: BILL_UNPAID (also a split that is not exactly what is left), PAID_TOO_MUCH (more paid than the bill, no
   *  change typed and none kept), BILL_ALREADY_PAID (money typed but nothing left to pay: another tablet paid meanwhile;
   *  nothing saved, 0257), BILL_CHANGED (payFor more than is left now: another tablet paid part meanwhile; nothing saved,
   *  0412), ORDER_NOT_READY, NOTE_REQUIRED, CUSTOMER_INACTIVE,
   *  INVALID_VALUE (one person twice on the tab), NEGATIVE_VALUE,
   *  CASH_BACK_TOO_BIG, NO_PERMISSION (a write-off without corrections), BILL_CLOSED; for a debt on a
   *  customer with the app: DEBT_NEEDS_CONFIRMATION (picked from the list, not asked), DEBT_NOT_CONFIRMED, DEBT_DENIED,
   *  DEBT_AMOUNT_CHANGED, NOT_FOUND (the request was taken back), CUSTOMER_NAME_TAKEN (their name is another customer's: give
   *  `name`), DEBT_NEEDS_INTERNET (the shop PC cannot ask the cloud), INSUFFICIENT_FUNDS (the extra back in cash in a
   *  currency the drawer has too little of). Answers the money handed back, in its currency, or null (REFUND CURRENCY RULE). */
  close(requestKey: string, idBill: number, settle: Settle): Promise<Handed | null>;
  /** Who sits at the bill with the app, and the debts asked of them (list_bill_debts). Errors: NOT_FOUND. */
  debts(idBill: number): Promise<BillDebts>;
  /** Asks a seated guest to confirm a debt of this amount, base currency (ask_debt); their phone asks them. Errors:
   *  DEBT_ALREADY_ASKED, CUSTOMER_LEFT, BILL_CLOSED, NOT_FOUND, INVALID_VALUE, NEGATIVE_VALUE, NUMBER_TOO_BIG, HYBRID_READ_ONLY. */
  askDebt(idJoin: number, amount: number): Promise<number>;
  /** Takes a request back while the bill is open (remove_debt_request); the same again answers the same. Errors:
   *  DEBT_ALREADY_USED, DEBT_REQUEST_ENDED, BILL_CLOSED, NOT_FOUND, HYBRID_READ_ONLY. */
  removeDebt(id: number): Promise<void>;
  kitchen(): Promise<KitchenLine[]>;
  /** Errors: BILL_CLOSED, NOT_FOUND. */
  setDone(idLine: number, done: boolean): Promise<void>;
  /** Calls onChange when a bill or an item changes anywhere in the business (Realtime); returns the way to stop. */
  watch(onChange: () => void): () => void;
}

/** An amount in the base currency at `rate` (exact decimal text, base units per 1 unit), exactly as the database's
 *  fn_to_base: amount × rate, rounded to 3 decimals half away from zero (MONEY IS A NUMBER RULE), in whole-number
 *  arithmetic on thousandths. Why not floats: $30 at 1,309.983333333333333 is 39,299.49999… exactly; a float can land on
 *  39,299.5 and round the other way, and "give all back" left the bill off. null for a rate that is not a plain decimal or
 *  an amount with more than 3 decimals. */
export function toBase(amount: number, rate: string): number | null {
  const m = /^(\d+)(?:\.(\d+))?$/.exec(rate.trim());
  const milli = Math.round(amount * 1000);
  if (!m || !Number.isSafeInteger(milli) || Math.abs(amount * 1000 - milli) > 1e-6) return null;
  const frac = m[2] ?? "";
  const num = BigInt(milli) * BigInt(m[1] + frac), den = 10n ** BigInt(frac.length);
  const neg = num < 0n, abs = neg ? -num : num;
  const r = (abs * 2n + den) / (2n * den);   // thousandths, half away from zero, as Postgres rounds numeric
  return Number(neg ? -r : r) / 1000;
}
/** The smallest amount in steps of 0.01 (CENT STEP RULE) that is worth at least `target` (base currency) at `rate`, as the
 *  database's fn_refund_money and keep the change work it out; null for a rate toBase cannot read. Used for change in another
 *  currency (CHANGE CURRENCY RULE, 0277). Example: 5,000 IQD at 1,310 is $3.82 (3.81 is worth only 4,991.1). */
export function coverIn(target: number, rate: string): number | null {
  const m = /^(\d+)(?:\.(\d+))?$/.exec(rate.trim());
  const tMilli = Math.round(target * 1000);
  if (!m || !Number.isSafeInteger(tMilli) || Math.abs(target * 1000 - tMilli) > 1e-6) return null;
  const frac = m[2] ?? "";
  const rateNum = BigInt(m[1] + frac), rateDen = 10n ** BigInt(frac.length);
  if (rateNum <= 0n) return null;
  if (rateNum === rateDen) return tMilli / 1000;
  // exact ceil(round(target / rate, 8) * 100) / 100, then step down by 0.01 if toBase overshoots target and one cent
  // less already rounds to target (matches fn_refund_money and fn_take_payment, 0418, 0420)
  const t = tMilli / 1000;
  const num = BigInt(tMilli) * rateDen * 100_000n;
  const rounded8 = (num * 2n + rateNum) / (2n * rateNum);
  const centsBig = (rounded8 + 999_999n) / 1_000_000n;
  let c = centsBig < 1n ? 1 : Number(centsBig);
  if (!Number.isSafeInteger(c)) return null;
  const worth = (cents: number) => toBase(cents / 100, rate);
  while (true) {
    const w = worth(c);
    if (w === null) return null;
    if (w >= t) break;
    c++;
  }
  while (c > 1) {
    const w = worth(c), prev = worth(c - 1);
    if (w === null || prev === null || w <= t || prev < t) break;
    c--;
  }
  return c / 100;
}
/** Change back in the payment's own currency: what was handed over minus the smallest cent-step amount that covers
 *  `target`, clamped to >= 0 (a 3-decimal foreign cash amount can cover `target` while sitting below coverIn's rounded cent). */
export function sameCurrencyChange(handed: number, target: number, rate: string): number {
  const need = coverIn(target, rate);
  return need === null ? 0 : Math.max(0, Math.round((handed - need) * 1000) / 1000);
}
/** One order line's subtotal rounded to 3 decimals half away from zero, matching Postgres fn_reservation_apply_line's
 *  ROUND(quantity * price_sell, 3). Uses exact integer thousandths (BigInt) so JS floats never round 0.3 × 1.005 down. */
export function lineAmount(quantity: number | string, price: number | string): number {
  const toMilli = (v: number | string): bigint | null => {
    const m = /^(-?)(\d+)(?:\.(\d+))?$/.exec((typeof v === "number" ? String(v) : v).trim());
    if (!m) {
      const n = Number(v);
      return Number.isFinite(n) ? BigInt(Math.round(n * 1000)) : null;
    }
    const mag = BigInt(m[2] + (m[3] ?? "").slice(0, 3).padEnd(3, "0"));
    return m[1] ? -mag : mag;
  };
  const q = toMilli(quantity), p = toMilli(price);
  if (q === null || p === null) return Math.round(Number(quantity) * Number(price) * 1000) / 1000;
  const prod = q * p, neg = prod < 0n, abs = neg ? -prod : prod;
  const r = (abs + 500n) / 1000n;   // thousandths, half away from zero
  return Number(neg ? -r : r) / 1000;
}
/** What is still to pay on a bill (base currency): its final total less what was paid; never below 0. */
export const leftToPay = (b: { finalTotal: number; paid: number }) => Math.max(0, Math.round((b.finalTotal - b.paid) * 1000) / 1000);
