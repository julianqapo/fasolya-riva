// shared/services/inventory.ts — what the Inventory page needs from the database: the products kept in stock with what is
// left (product.item_left), each one's batches (product_finish) and what left them other than by sale
// (product_finish_movement), the batches' costs (read_costs, COST READ RULE), and the functions that change them
// (receive_stock for a batch made in-house, record_damage, record_write_off, record_consumption,
// record_return_to_supplier, cancel_movement, correct_batch, delete_unused_batch). The page knows only this interface;
// services.container.ts gives it the Supabase one.
import type { Currency } from "./bills.ts";
import type { Unit } from "./menu.ts";
import type { LocalText } from "./text.ts";

/** A product kept in stock and how many units are left over all its batches; from the batches that still hold some:
 *  `share` what is left of what they held (0–1, the stock bar), `batches` how many, `expiry` the soonest date, and
 *  `costEach` / `value` in the base currency (null when this login may not see costs, COST READ RULE). */
export type StockItem = { id: number; name: LocalText; section: LocalText | null; unit: Unit; isActive: boolean; left: number;
  share: number; batches: number; expiry: string | null;
  /** How many of the units left are past their expiry date ("20 left, 5 expired": EXPIRED STOCK RULE); that day itself is still good. */
  expired: number; costEach: number | null; value: number | null };
/** Under a quarter of what its live batches held: shown as Low (a display rule only; the database keeps no minimum). */
export const isLow = (x: StockItem) => x.left > 0 && x.share < 0.25;
/** The product open on the right has left the list the screen holds (its last unit taken out under "In stock", or a new
 *  filter or search), so the page closes it; `rows` null: the list is still loading, nothing is decided yet. Why: the
 *  page kept it open with no row to show, so a phone showed "Pick a product" with no Back and a large screen an empty
 *  part (owner, 2026-12-08). */
export const pickedGone = (picked: number | null, rows: { id: number }[] | null) =>
  picked !== null && rows !== null && !rows.some((r) => r.id === picked);

/** One batch: bought on an invoice (`invoiceNumber`: the number staff see, inv_num, never the row id; `supplier` its
 *  supplier's name) or made in-house. `totalCost` in its own currency (the invoice's, or the base for
 *  one made in-house) and `costBase` for one unit in the base currency: null when this login may not see costs. */
export type Batch = { id: number; source: "purchase" | "production"; idInvoice: number | null; invoiceNumber: number | null; supplier: string | null; currency: Currency; quantity: number;
  left: number; totalCost: number | null; costBase: number | null; expiry: string | null;
  /** Past its expiry date, in the business's own day. */
  isExpired: boolean; createdAt: Date };

/** How stock left a batch other than by sale: what staff record (LossKind) and what cancels it. */
export type LossKind = "damaged" | "write_off" | "consumed" | "returned_to_supplier";
export type Movement = { id: number; idBatch: number; type: LossKind | "sold"; quantity: number; note: string | null;
  cancelled: boolean; createdAt: Date };

/** A product's batches and stock outs are read 50 at a time, newest first (STRICT SCREEN RULES 18, 2026-12-11). Why: they
 *  were read all at once. Example: a bakery records the flour it uses every day (product_finish_movement.type 'consumed');
 *  after a few years 3,000 rows did not come in one 10-second read, and Flour never opened. */
export const DETAIL_PAGE = 50;
/** How many of each the screen shows: 50 at first, 50 more each time the person scrolls to the end of one. */
export type DetailWant = { batches: number; outs: number };
/** The chosen product's newest batches and stock outs (sales and the rows that cancel one left out), and how many of each
 *  there are. */
export type ProductDetail = { batches: Batch[]; batchTotal: number; movements: Movement[]; movementTotal: number };

/** One product's line from its live batches (each with what it held, what is left, its expiry and its unit cost in the
 *  base currency). `today` ("2026-12-15", the business's day): what is expired is counted by it. `costsSeen` false: this login may not see costs, so cost each and value stay null. */
export function summary(p: Pick<StockItem, "id" | "name" | "section" | "unit" | "isActive" | "left">,
  live: { quantity: number; left: number; expiry: string | null; costBase: number | null }[], costsSeen: boolean, today = ""): StockItem {
  const held = live.reduce((s, b) => s + b.quantity, 0);
  // money to 3 decimals, as list_stock rounds it (MONEY IS A NUMBER RULE): a $0.40 bag stays $0.40, never $0
  const milli = (n: number) => Math.round(n * 1000) / 1000;
  const worth = costsSeen ? live.reduce((s, b) => s + b.left * (b.costBase ?? 0), 0) : null;
  const value = worth === null ? null : milli(worth);
  const leftLive = live.reduce((s, b) => s + b.left, 0);
  const expiry = live.map((b) => b.expiry).filter((e): e is string => !!e).sort()[0] ?? null;
  return { ...p, share: held > 0 ? Math.min(1, leftLive / held) : 0, batches: live.length, expiry, value,
    expired: live.reduce((s, b) => s + (b.expiry && b.expiry < today ? b.left : 0), 0),
    // the cost of one unit keeps 6 decimals (UNIT COST RULE, 0349): a gram of flour is $0.00036, never $0
    costEach: worth !== null && leftLive > 0 ? Math.round(worth / leftLive * 1e6) / 1e6 : null };
}

export type InventoryData = { base: Currency; items: StockItem[] };

/** The Inventory table's columns the database sorts by (list_stock, TABLE READ RULE); cost and value only for a login that
 *  sees costs. */
export type StockSort = "name" | "section" | "left" | "cost" | "value" | "expiry";
export type StockFilter = "all" | "in" | "out";
/** What the person chose for the table, and how many rows the screen already has. */
export type StockQuery = { filter: StockFilter; search: string; sort: StockSort; descending: boolean; language: "en" | "ar" | "syr" | "ku";
  offset: number };
/** One page of the table: up to 50 rows, how many match, the counts per filter (search applied), and the footer's totals
 *  over every matching row (value null without the cost permission). */
export type StockPage = { base: Currency; rows: StockItem[]; total: number; counts: Record<StockFilter, number>; batches: number;
  value: number | null; costsSeen: boolean };
export interface InventoryDb {
  /** Every stock product at once: for the Dashboard's counts only; the Inventory table uses list. */
  load(): Promise<InventoryData>;
  /** One page of the Inventory table, sorted, filtered and counted by the database (list_stock, TABLE READ RULE).
   *  Errors: NO_PERMISSION (sort by cost or value without the cost permission), INVALID_VALUE. */
  list(q: StockQuery): Promise<StockPage>;
  /** The product's newest batches and stock outs, as many as `want` asks (50 of each when left out), and how many of each
   *  there are (list_stock_outs). Errors: NOT_FOUND (a product not in this business). */
  product(idProduct: number, want?: DetailWant): Promise<ProductDetail>;
  /** A batch made in-house, its total in the base currency. Errors: PRODUCT_IS_PREPARED, NEGATIVE_VALUE, NOT_FOUND. */
  produce(requestKey: string, idProduct: number, quantity: number, totalCost: number, expiry: string | null): Promise<void>;
  /** Units out of the batch staff found. Errors: NEGATIVE_VALUE, INSUFFICIENT_STOCK, INVALID_VALUE (a return from a batch
   *  made in-house), OVERPAY (a return on a paid invoice before the supplier's refund), NOT_FOUND. */
  loss(requestKey: string, kind: LossKind, idBatch: number, quantity: number, note: string | null): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, MOVEMENT_LINKED (a sale), NOT_FOUND, REQUEST_KEY_REUSED. The same
   *  key again ("Try again" after a lost reply) returns the first result instead of ALREADY_CANCELLED (0248). */
  cancelMovement(requestKey: string, id: number, note: string): Promise<void>;
  /** The right quantity and total (the batch's currency). Errors: BATCH_TOO_SMALL, BATCH_BUSY, OVERPAY, NEGATIVE_VALUE. */
  correct(idBatch: number, quantity: number, totalCost: number, note: string | null): Promise<void>;
  /** Only a batch nothing was taken from. Errors: BATCH_HAS_MOVEMENTS, OVERPAY (its invoice is paid: the supplier's refund first), NOT_FOUND. */
  removeBatch(idBatch: number): Promise<void>;
}
