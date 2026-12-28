// shared/services/inventory.ts — what the Inventory page needs from the database: the products kept in stock with what is
// left (product.item_left), each one's batches (product_finish) and what left them other than by sale
// (product_finish_movement), the batches' costs (read_costs, COST READ RULE), and the functions that change them
// (record_damage, record_write_off, record_consumption, record_return_to_supplier, cancel_movement, and the Supplier
// page's correct_batch and delete_unused_batch). No batch is made here: stock comes in on a supplier's paper (STOCK FROM AN
// INVOICE RULE, 0371). The page knows only this interface;
// services.container.ts gives it the Supabase one.
import type { Currency } from "./bills.ts";
import type { Unit } from "./menu.ts";
import type { LocalText } from "./text.ts";

/** A product kept in stock and how many units are left over all its batches; from the batches that still hold some:
 *  `share` what is left of what they held (0–1, the stock bar), `batches` how many, `expiry` the soonest date, and
 *  `costEach` / `value` in the base currency (null when this login may not see costs, COST READ RULE). */
export type StockItem = { id: number; name: LocalText; section: LocalText | null; unit: Unit; isActive: boolean; left: number;
  /** The number at which it is Low, in its own unit (product.low_stock_limit); null: no warning. */
  lowLimit: number | null;
  share: number; batches: number; expiry: string | null;
  /** How many of the units left are past their expiry date ("20 left, 5 expired": EXPIRED STOCK RULE); that day itself is still good. */
  expired: number; costEach: number | null; value: number | null };
/** At or below the number staff set for it, also when none is left; none set, never (LOW STOCK RULE, 0353: the same test as
 *  list_stock's 'low' filter). */
export const isLow = (x: Pick<StockItem, "left" | "lowLimit">) => x.lowLimit !== null && x.left <= x.lowLimit;
/** The product open on the right has left the list the screen holds (its last unit taken out under "In stock", or a new
 *  filter or search), so the page closes it; `rows` null: the list is still loading, nothing is decided yet. Why: the
 *  page kept it open with no row to show, so a phone showed "Pick a product" with no Back and a large screen an empty
 *  part (owner, 2026-12-08). */
export const pickedGone = (picked: number | null, rows: { id: number }[] | null) =>
  picked !== null && rows !== null && !rows.some((r) => r.id === picked);

/** One batch: bought on an invoice (`invoiceNumber`: the number staff see, inv_num, never the row id; `supplier` its
 *  supplier's name), or made in-house before 0371 (no invoice: `idInvoice` null). `totalCost` in its own currency (the invoice's, or the
 *  base for one made in-house) and `costBase` for one unit in the base currency: null when this login may not see costs. */
export type Batch = { id: number; idInvoice: number | null; invoiceNumber: number | null; supplier: string | null; currency: Currency; quantity: number;
  left: number; totalCost: number | null; costBase: number | null; expiry: string | null;
  /** Past its expiry date, in the business's own day. */
  isExpired: boolean; createdAt: Date };

/** How stock left a batch other than by sale: what staff record (LossKind) and what cancels it. */
export type LossKind = "damaged" | "write_off" | "consumed" | "returned_to_supplier";
export type Movement = { id: number; idBatch: number; type: LossKind | "sold"; quantity: number; note: string | null;
  cancelled: boolean; createdAt: Date };

/** A product's batches (live batches first, expired and soonest-expiring first, then depleted newest first) and stock
 *  outs (newest first) are read 50 at a time (STRICT SCREEN RULES 18, 2026-12-11). Why: they were read all at once.
 *  Example: a bakery records the flour it uses every day (product_finish_movement.type 'consumed'); after a few years
 *  3,000 rows did not come in one 10-second read, and Flour never opened. */
export const DETAIL_PAGE = 50;
/** How many of each the screen shows: 50 at first, 50 more each time the person scrolls to the end of one. */
export type DetailWant = { batches: number; outs: number };
/** The chosen product's batches (live soonest-expiry first, then depleted newest first) and stock outs (sales and the
 *  rows that cancel one left out), and how many of each there are. */
export type ProductDetail = { batches: Batch[]; batchTotal: number; movements: Movement[]; movementTotal: number };

/** The Inventory table's columns the database sorts by (list_stock, TABLE READ RULE); cost and value only for a login that
 *  sees costs. */
export type StockSort = "name" | "section" | "left" | "cost" | "value" | "expiry";
export type StockFilter = "all" | "in" | "low" | "out";
/** What the person chose for the table, and how many rows the screen already has. */
export type StockQuery = { filter: StockFilter; search: string; sort: StockSort; descending: boolean; language: "en" | "ar" | "syr" | "ku";
  offset: number };
/** One page of the table: up to 50 rows, how many match, the counts per filter (search applied), and the footer's totals
 *  over every matching row (value null without the cost permission). */
export type StockPage = { base: Currency; rows: StockItem[]; total: number; counts: Record<StockFilter, number>; batches: number;
  value: number | null; costsSeen: boolean };
export interface InventoryDb {
  /** One page of the Inventory table, sorted, filtered and counted by the database (list_stock, TABLE READ RULE).
   *  Errors: NO_PERMISSION (sort by cost or value without the cost permission), INVALID_VALUE. */
  list(q: StockQuery): Promise<StockPage>;
  /** The product's batches (live expired/soonest-expiring first, then depleted newest first) and newest stock outs, as
   *  many as `want` asks (50 of each when left out), and how many of each there are (list_stock_outs). Errors: NOT_FOUND
   *  (a product not in this business). */
  product(idProduct: number, want?: DetailWant): Promise<ProductDetail>;
  /** The number at which it is Low, or null for no warning (set_low_stock_limit, 0353). Sent again it changes nothing, so it
   *  needs no request key. Errors: NEGATIVE_VALUE, QUANTITY_DECIMALS, NUMBER_TOO_BIG, NOT_FOUND, NO_PERMISSION. */
  setLowLimit(idProduct: number, limit: number | null): Promise<void>;
  /** Units out of the batch staff found. Errors: NEGATIVE_VALUE, INSUFFICIENT_STOCK, INVALID_VALUE (a return from a batch
   *  made in-house), OVERPAY (a return on a paid invoice before the supplier's refund), NOT_FOUND. */
  loss(requestKey: string, kind: LossKind, idBatch: number, quantity: number, note: string | null): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, MOVEMENT_LINKED (a sale), NOT_FOUND, REQUEST_KEY_REUSED. The same
   *  key again ("Try again" after a lost reply) returns the first result instead of ALREADY_CANCELLED (0248). */
  cancelMovement(requestKey: string, id: number, note: string): Promise<void>;
  /** The right quantity, total (the batch's currency) and optionally expiry date ("YYYY-MM-DD", or null to clear;
   *  omitted keeps the existing expiry). Errors: BATCH_TOO_SMALL, BATCH_BUSY, OVERPAY, NEGATIVE_VALUE, EXPIRY_INVALID. */
  correct(idBatch: number, quantity: number, totalCost: number, note: string | null, expiry?: string | null): Promise<void>;
  /** Only a batch nothing was taken from. Errors: BATCH_HAS_MOVEMENTS, OVERPAY (its invoice is paid: the supplier's refund first), NOT_FOUND. */
  removeBatch(idBatch: number): Promise<void>;
}
