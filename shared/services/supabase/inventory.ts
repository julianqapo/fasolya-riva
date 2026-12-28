// shared/services/supabase/inventory.ts — the Inventory service on the cloud: reads the stock products, their batches and
// losses (their read policies limit every row to the login's business), the costs only through read_costs (COST READ
// RULE), and changes stock only through the database functions (RPC ONLY RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Currency } from "../bills.ts";
import type { Unit } from "../menu.ts";
import { DETAIL_PAGE, type InventoryDb, type LossKind, type Movement, type StockItem } from "../inventory.ts";
import type { LocalText } from "../text.ts";
import { errorCode } from "../errors.ts";
import { PAGE } from "./pages.ts";
import { caller } from "./rpc.ts";
import { readCurrencies } from "./currencies.ts";
import { businessZone, dateField } from "../zone.ts";

/** Today in the business's own zone, as a date column holds it: a batch dated before it is expired. */
const todayDate = () => dateField(new Date(), businessZone());

const one = <T,>(v: T | T[] | null): T | null => (Array.isArray(v) ? v[0] ?? null : v);
type StockRow = { id: number; name: LocalText; section: LocalText | null; unit: Unit; is_active: boolean; left: number | string; low_stock_limit: number | string | null;
  share: number | string; batches: number; expiry: string | null; expired_left: number | string; cost_each: number | string | null; value: number | string | null };
const num = (v: number | string | null) => (v === null ? null : Number(v));
type Inv = { id_currency: number; inv_num: number; supplier: { name: string } | { name: string }[] | null };
type BatchRow = { id: number; id_invoice: number | null; quantity: number | string; item_left: number | string;
  expiry_date: string | null; created_at: string; invoice: Inv | Inv[] | null };
type OutRow = { id: number; id_product_finish: number; type: Movement["type"]; quantity: number | string; note: string | null; cancelled: boolean;
  created_at: string };
/** The offsets of the reads that hold `n` rows, `size` a read. */
const reads = (n: number, size: number) => Array.from({ length: Math.ceil(n / size) }, (_, i) => i * size);
/** Each row once: two reads are two moments, and a row new between them pushes another into both. */
const once = <R extends { id: number }>(rows: R[]) => rows.filter((r, i) => rows.findIndex((x) => x.id === r.id) === i);
const FN: Record<LossKind, string> = { damaged: "record_damage", write_off: "record_write_off", consumed: "record_consumption",
  returned_to_supplier: "record_return_to_supplier" };

export function supabaseInventory(client: SupabaseClient, onLoginGone: (code: string) => void): InventoryDb {
  const { call, rows } = caller(client, onLoginGone);
  // every currency, also one turned off later: a batch's cost shows in its own invoice's currency
  const currencies = async () => (await readCurrencies(client, rows)).all;
  return {
    // the Inventory table: one page sorted, filtered and counted by the database (list_stock, TABLE READ RULE)
    async list(q) {
      const [page, cur] = await Promise.all([
        call<{ rows: StockRow[]; total: number; counts: { all: number; in: number; out: number; low: number }; batches: number | string; value: number | string | null;
          costs_seen: boolean }>("list_stock", { p_filter: q.filter, p_search: q.search, p_sort: q.sort, p_descending: q.descending,
          p_language: q.language, p_offset: q.offset }),
        currencies(),
      ]);
      const rows: StockItem[] = page.rows.map((r) => ({ id: r.id, name: r.name, section: r.section, unit: r.unit, isActive: r.is_active,
        left: Number(r.left), lowLimit: num(r.low_stock_limit),
        share: Number(r.share), batches: r.batches, expiry: r.expiry,
        expired: Number(r.expired_left),
        costEach: num(r.cost_each), value: num(r.value) }));
      return { base: cur.find((c) => c.isBase) ?? cur[0], rows, total: page.total, counts: page.counts, batches: Number(page.batches),
        value: num(page.value), costsSeen: page.costs_seen };
    },
    // Live batches (item_left > 0) first in FEFO order — expired and soonest-expiring first, then oldest without expiry
    // (sql/RULES.md: record_write_off; fn_place_order_line) — followed by depleted batches (item_left <= 0), newest first,
    // 100 a read (the shop PC's cap), plus stock outs (50 a page, list_stock_outs), and how many of each there are.
    async product(idProduct, want = { batches: DETAIL_PAGE, outs: DETAIL_PAGE }) {
      const cols = "id, id_invoice, quantity, item_left, expiry_date, created_at, invoice:invoice!product_finish_invoice_fkey(id_currency, inv_num, supplier:supplier!invoice_supplier_fkey(name))";
      const [livePages, batchTotal, outPages, cur] = await Promise.all([
        Promise.all(reads(want.batches, PAGE).map((from) => rows<BatchRow[]>(client.from("product_finish")
          .select(cols).eq("id_product", idProduct).gt("item_left", 0)
          .order("expiry_date", { ascending: true, nullsFirst: false })
          .order("created_at", { ascending: true }).order("id", { ascending: true })
          .range(from, Math.min(from + PAGE, want.batches) - 1)))),
        rows<number | null>(client.from("product_finish").select("id", { count: "exact", head: true }).eq("id_product", idProduct)
          .then((r) => ({ data: r.count, error: r.error }))),
        Promise.all(reads(want.outs, DETAIL_PAGE).map((offset) => call<{ rows: OutRow[]; total: number }>("list_stock_outs",
          { p_id_product: idProduct, p_offset: offset }))),
        currencies(),
      ]);
      const liveRows = once(livePages.flat());
      const needEmpty = liveRows.length < want.batches && (batchTotal === null || liveRows.length < batchTotal)
        ? want.batches - liveRows.length : 0;
      const emptyPages = needEmpty > 0
        ? await Promise.all(reads(needEmpty, PAGE).map((from) => rows<BatchRow[]>(client.from("product_finish")
          .select(cols).eq("id_product", idProduct).lte("item_left", 0)
          .order("created_at", { ascending: false }).order("id", { ascending: false })
          .range(from, Math.min(from + PAGE, needEmpty) - 1))))
        : [];
      const batchRows = once([...liveRows, ...emptyPages.flat()]);
      // costs only through read_costs, one read per 100 batches (it takes at most 1000 ids); a login without the right sees
      // none (the stock still shows)
      const costChunks = reads(batchRows.length, PAGE).map((from) => batchRows.slice(from, from + PAGE));
      const costs = (await Promise.all(costChunks.filter((p) => p.length).map((p) => call<{ id: number; cost: number | string;
        cost_base: number | string; total_cost: number | string | null }[]>("read_costs", { p_kind: "batch", p_ids: p.map((b) => b.id) })
        .catch((e) => { if (errorCode(e) === "NO_PERMISSION") return []; throw e; })))).flat();
      const base = cur.find((c) => c.isBase) ?? cur[0];
      const cost = new Map(costs.map((c) => [c.id, c]));
      return {
        batches: batchRows.map((b) => {
          const c = cost.get(b.id);
          const q = Number(b.quantity);
          return { id: b.id, idInvoice: b.id_invoice, invoiceNumber: one(b.invoice)?.inv_num ?? null,
            supplier: one(one(b.invoice)?.supplier ?? null)?.name ?? null, quantity: q, left: Number(b.item_left),
            currency: cur.find((x) => x.id === one(b.invoice)?.id_currency) ?? base,
            totalCost: c ? (c.total_cost === null ? Math.round(Number(c.cost) * q * 1000) / 1000 : Number(c.total_cost)) : null,   // 3 decimals, as the database keeps money
            costBase: c ? Number(c.cost_base) : null, expiry: b.expiry_date, isExpired: b.expiry_date !== null && b.expiry_date < todayDate(), createdAt: new Date(b.created_at) };
        }),
        batchTotal: batchTotal ?? 0,
        movements: once(outPages.flatMap((p) => p.rows)).map((m) => ({ id: m.id, idBatch: m.id_product_finish, type: m.type,
          quantity: Math.abs(Number(m.quantity)), note: m.note, cancelled: m.cancelled, createdAt: new Date(m.created_at) })),
        movementTotal: outPages[0]?.total ?? 0,
      };
    },
    async setLowLimit(idProduct, limit) { await call("set_low_stock_limit", { p_id_product: idProduct, p_limit: limit }); },
    async loss(requestKey, kind, idBatch, quantity, note) {
      await call(FN[kind], { p_request_key: requestKey, p_id_product_finish: idBatch, p_quantity: quantity, p_note: note?.trim() || null });
    },
    async cancelMovement(requestKey, id, note) {
      await call("cancel_movement", { p_id_product_finish_movement: id, p_note: note?.trim() || null, p_request_key: requestKey });
    },
    async correct(idBatch, quantity, totalCost, note, expiry) {
      await call("correct_batch", { p_id_product_finish: idBatch, p_quantity: quantity, p_total_cost: totalCost, p_note: note?.trim() || null,
        ...(expiry !== undefined ? { p_expiry_date: expiry, p_set_expiry: true } : {}) });
    },
    async removeBatch(idBatch) { await call("delete_unused_batch", { p_id_product_finish: idBatch }); },
  };
}
