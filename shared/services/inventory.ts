// shared/services/inventory.ts — what the Inventory page needs from the database: the products kept in stock with what is
// left (product.item_left), each one's batches (product_finish) and what left them other than by sale
// (product_finish_movement), the batches' costs (read_costs, COST READ RULE), and the functions that change them
// (receive_stock for a batch made in-house, record_damage, record_write_off, record_consumption,
// record_return_to_supplier, cancel_movement, correct_batch, delete_unused_batch). The page knows only this interface;
// services.container.ts picks the real one (Supabase) or the pretend one (mock).
import type { Currency } from "./bills.ts";
import type { Unit } from "./menu.ts";
import { pickText, type LocalText } from "./text.ts";

/** A product kept in stock and how many units are left over all its batches; from the batches that still hold some:
 *  `share` what is left of what they held (0–1, the stock bar), `batches` how many, `expiry` the soonest date, and
 *  `costEach` / `value` in the base currency (null when this login may not see costs, COST READ RULE). */
export type StockItem = { id: number; name: LocalText; section: LocalText | null; unit: Unit; isActive: boolean; left: number;
  share: number; batches: number; expiry: string | null; costEach: number | null; value: number | null };
/** Under a quarter of what its live batches held: shown as Low (a display rule only; the database keeps no minimum). */
export const isLow = (x: StockItem) => x.left > 0 && x.share < 0.25;

/** One batch: bought on an invoice (`invoiceNumber`: the number staff see, inv_num, never the row id; `supplier` its
 *  supplier's name) or made in-house. `totalCost` in its own currency (the invoice's, or the base for
 *  one made in-house) and `costBase` for one unit in the base currency: null when this login may not see costs. */
export type Batch = { id: number; source: "purchase" | "production"; idInvoice: number | null; invoiceNumber: number | null; supplier: string | null; currency: Currency; quantity: number;
  left: number; totalCost: number | null; costBase: number | null; expiry: string | null; createdAt: Date };

/** How stock left a batch other than by sale: what staff record (LossKind) and what cancels it. */
export type LossKind = "damaged" | "write_off" | "consumed" | "returned_to_supplier";
export type Movement = { id: number; idBatch: number; type: LossKind | "sold"; quantity: number; note: string | null;
  isReversal: boolean; cancelled: boolean; createdAt: Date };

/** One product's line from its live batches (each with what it held, what is left, its expiry and its unit cost in the
 *  base currency). `costsSeen` false: this login may not see costs, so cost each and value stay null. */
export function summary(p: Pick<StockItem, "id" | "name" | "section" | "unit" | "isActive" | "left">,
  live: { quantity: number; left: number; expiry: string | null; costBase: number | null }[], costsSeen: boolean): StockItem {
  const held = live.reduce((s, b) => s + b.quantity, 0);
  const value = costsSeen ? Math.round(live.reduce((s, b) => s + b.left * (b.costBase ?? 0), 0)) : null;
  const leftLive = live.reduce((s, b) => s + b.left, 0);
  const expiry = live.map((b) => b.expiry).filter((e): e is string => !!e).sort()[0] ?? null;
  return { ...p, share: held > 0 ? Math.min(1, leftLive / held) : 0, batches: live.length, expiry, value,
    costEach: value !== null && leftLive > 0 ? Math.round(value / leftLive) : null };
}

export type InventoryData = { base: Currency; items: StockItem[] };

/** The Inventory table's columns the database sorts by (list_stock, TABLE READ RULE); cost and value only for a login that
 *  sees costs. */
export type StockSort = "name" | "section" | "left" | "cost" | "value" | "expiry";
export type StockFilter = "all" | "in" | "out";
/** What the person chose for the table, and how many rows the screen already has. */
export type StockQuery = { filter: StockFilter; search: string; sort: StockSort; descending: boolean; language: "en" | "ar" | "syr" | "ku";
  offset: number };
/** One page of the table: up to PAGE rows, how many match, the counts per filter (search applied), and the footer's totals
 *  over every matching row (value null without the cost permission). */
export type StockPage = { base: Currency; rows: StockItem[]; total: number; counts: Record<StockFilter, number>; batches: number;
  value: number | null; costsSeen: boolean };
export const PAGE = 50;

/** The page list_stock answers, worked out from every product: for the pretend service and its tests. Same order as the
 *  database: the chosen column, empty values last either way, then id. */
export function pageOf(items: StockItem[], q: StockQuery, base: Currency, costsSeen: boolean): StockPage {
  const needle = q.search.trim().toLowerCase();
  const found = items.filter((x) => !needle || Object.values(x.name).some((n) => n?.toLowerCase().includes(needle)));
  const shown = found.filter((x) => q.filter === "all" || (q.filter === "in") === (x.left > 0));
  const key = (x: StockItem): string | number | null => ({ name: pickText(x.name, q.language), section: x.section ? pickText(x.section, q.language) : null,
    left: x.left, cost: x.costEach, value: x.value, expiry: x.expiry })[q.sort];
  const sorted = [...shown].sort((a, b) => {
    const ka = key(a), kb = key(b);
    if (ka === null || kb === null) return ka === kb ? a.id - b.id : ka === null ? 1 : -1;
    const c = typeof ka === "number" ? ka - (kb as number) : String(ka).localeCompare(String(kb));
    return c !== 0 ? (q.descending ? -c : c) : a.id - b.id;
  });
  return { base, rows: sorted.slice(q.offset, q.offset + PAGE), total: shown.length,
    counts: { all: found.length, in: found.filter((x) => x.left > 0).length, out: found.filter((x) => x.left <= 0).length },
    batches: shown.reduce((n, x) => n + x.batches, 0), value: costsSeen ? shown.reduce((n, x) => n + (x.value ?? 0), 0) : null, costsSeen };
}

export interface InventoryDb {
  /** Every stock product at once: for the Dashboard's counts only; the Inventory table uses list. */
  load(): Promise<InventoryData>;
  /** One page of the Inventory table, sorted, filtered and counted by the database (list_stock, TABLE READ RULE).
   *  Errors: NO_PERMISSION (sort by cost or value without the cost permission), INVALID_VALUE. */
  list(q: StockQuery): Promise<StockPage>;
  /** The product's batches, newest first, and the losses recorded on them (sales left out). */
  product(idProduct: number): Promise<{ batches: Batch[]; movements: Movement[] }>;
  /** A batch made in-house, its total in the base currency. Errors: PRODUCT_IS_PREPARED, NEGATIVE_VALUE, NOT_FOUND. */
  produce(requestKey: string, idProduct: number, quantity: number, totalCost: number, expiry: string | null): Promise<void>;
  /** Units out of the batch staff found. Errors: NEGATIVE_VALUE, INSUFFICIENT_STOCK, INVALID_VALUE (a return from a batch
   *  made in-house), NOT_FOUND. */
  loss(requestKey: string, kind: LossKind, idBatch: number, quantity: number, note: string | null): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, MOVEMENT_LINKED (a sale), NOT_FOUND. */
  cancelMovement(id: number, note: string): Promise<void>;
  /** The right quantity and total (the batch's currency). Errors: BATCH_TOO_SMALL, BATCH_BUSY, OVERPAY, NEGATIVE_VALUE. */
  correct(idBatch: number, quantity: number, totalCost: number, note: string | null): Promise<void>;
  /** Only a batch nothing was taken from. Errors: BATCH_HAS_MOVEMENTS, NOT_FOUND. */
  removeBatch(idBatch: number): Promise<void>;
}
