// shared/services/supabase/suppliers.ts — the Suppliers service on the cloud: reads suppliers, what is due to each,
// invoices with their batches and money (their read policies limit every row to the login's business and permissions),
// and changes them only through the database functions (RPC ONLY RULE). A cost is sent only as the total on the
// supplier's paper (MINIMUM INPUT RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Currency } from "../bills.ts";
import type { Unit } from "../menu.ts";
import type { Invoice, InvoiceLine, InvoiceMoney, InvoiceStatus, SuppliersDb } from "../suppliers.ts";
import { fullName } from "../menu.ts";
import type { LocalText } from "../text.ts";
import { caller } from "./rpc.ts";
import { readCurrencies } from "./currencies.ts";
import { allPages, PAGE } from "./pages.ts";
import { DbError, errorCode } from "../errors.ts";

type InvoiceRow = { id: number; inv_num: number; id_supplier: number; id_currency: number; total: number | string; final_total: number | string;
  amount_paid: number | string; is_paid: boolean; created_at: string; due_date: string | null };
// a paper's line as fn_receive_lines reads it: a known product by its id, a new one by its name in the four languages
const lineJson = (l: InvoiceLine) => ({
  ...("id" in l.product ? { id_product: l.product.id } : { name: fullName(l.product.name), id_menu: l.product.idMenu, unit: l.product.unit }),
  quantity: l.quantity, total: l.total, expiry: l.expiry, barcode: l.barcode });
const one = <T,>(v: T | T[] | null): T | null => (Array.isArray(v) ? v[0] ?? null : v);

export function supabaseSuppliers(client: SupabaseClient, onLoginGone: (code: string) => void): SuppliersDb {
  const { call, rows } = caller(client, onLoginGone);
  // the batches' totals from read_costs (COST READ RULE); a batch saved before total_cost existed has only its unit cost,
  // so its total is that times the quantity. Someone not allowed to see costs gets none (the invoice still shows).
  const batchCosts = async (ids: number[]) => {
    const out = new Map<number, { cost: number; total: number | null }>();
    if (!ids.length) return out;
    try {
      const data = await call<{ id: number; cost: number | string; total_cost: number | string | null }[]>("read_costs", { p_kind: "batch", p_ids: ids });
      for (const c of data ?? []) out.set(c.id, { cost: Number(c.cost), total: c.total_cost === null ? null : Number(c.total_cost) });
    } catch (e) { if (errorCode(e) !== "NO_PERMISSION") throw e; }
    return out;
  };
  const currencies = () => readCurrencies(client, rows);   // all: to show any row; on: to offer for new money
  const invoice = (r: InvoiceRow, cur: Currency[]): Invoice => ({ id: r.id, number: r.inv_num, idSupplier: r.id_supplier,
    currency: cur.find((c) => c.id === r.id_currency) ?? cur[0], total: Number(r.total), finalTotal: Number(r.final_total),
    paid: Number(r.amount_paid), isPaid: r.is_paid, createdAt: new Date(r.created_at), dueDate: r.due_date });
  const INVOICE = "id, inv_num, id_supplier, id_currency, total, final_total, amount_paid, is_paid, created_at, due_date";

  return {
    async load() {
      const [list, due, { all: cur, on }] = await Promise.all([
        allPages((from) => rows<{ id: number; name: string; email: string | null; is_active: boolean }[]>(client.from("supplier")
          .select("id, name, email, is_active").eq("is_deleted", false).order("name").order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id_supplier: number; total_due_base: number | string }[]>(client.from("business_supplier_summary")
          .select("id_supplier, total_due_base").order("id_supplier").order("id_currency").range(from, from + PAGE - 1))),
        currencies(),
      ]);
      const dueOf = (id: number) => due.filter((d) => d.id_supplier === id).reduce((s, d) => s + Number(d.total_due_base), 0);
      return {
        base: cur.find((c) => c.isBase) ?? cur[0], currencies: on,
        suppliers: list.map((s) => ({ id: s.id, name: s.name, email: s.email, isActive: s.is_active, due: dueOf(s.id) }))
          .sort((a, b) => Number(b.due > 0) - Number(a.due > 0)),
      };
    },
    async currencies() {
      const { on } = await currencies();
      return { base: on.find((c) => c.isBase) ?? on[0], currencies: on };
    },
    // the Suppliers table: one page sorted, searched and counted by the database (list_suppliers, TABLE READ RULE)
    async page(q) {
      const r = await call<{ rows: { id: number; name: string; email: string | null; is_active: boolean; invoices: number | null; due: number | string | null }[];
        total: number; due: number | string | null; money_seen: boolean }>("list_suppliers",
        { p_search: q.search, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, due: r.due === null ? null : Number(r.due), moneySeen: r.money_seen,
        rows: r.rows.map((x) => ({ id: x.id, name: x.name, email: x.email, isActive: x.is_active, invoices: x.invoices, due: x.due === null ? 0 : Number(x.due) })) };
    },
    async supplier(id) {
      const [rows_, due] = await Promise.all([
        rows<{ id: number; name: string; email: string | null; is_active: boolean }[]>(client.from("supplier").select("id, name, email, is_active")
          .eq("id", id).eq("is_deleted", false).limit(1)),
        // the money is read only by the supplier money permissions (FINANCE READ RULE): without one it is 0, never shown
        allPages((from) => rows<{ total_due_base: number | string }[]>(client.from("business_supplier_summary").select("total_due_base")
          .eq("id_supplier", id).order("id_currency").range(from, from + PAGE - 1))),
      ]);
      const s = rows_[0];
      if (!s) throw new DbError("NOT_FOUND", "supplier not found");
      return { id: s.id, name: s.name, email: s.email, isActive: s.is_active, due: due.reduce((a, d) => a + Number(d.total_due_base), 0) };
    },
    // a supplier's invoices: one page filtered, sorted and counted by the database (list_supplier_invoices, TABLE READ RULE)
    async invoicePage(q) {
      type Row = { id: number; inv_num: number; created_at: string; due_date: string | null; id_currency: number; total: number | string;
        final_total: number | string; amount_paid: number | string; left: number | string; is_paid: boolean; status: InvoiceStatus; days_late: number | null };
      const [r, { all: cur }] = await Promise.all([
        call<{ rows: Row[]; total: number; today: string; counts: { all: number; overdue: number; open: number; paid: number };
          bought: number | string; paid: number | string; due: number | string; overdue_due: number | string }>("list_supplier_invoices",
          { p_id_supplier: q.idSupplier, p_status: q.filter, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset }),
        currencies(),
      ]);
      return { total: r.total, today: r.today, counts: r.counts, bought: Number(r.bought), paid: Number(r.paid), due: Number(r.due),
        overdueDue: Number(r.overdue_due),
        rows: r.rows.map((x) => ({ ...invoice({ ...x, id_supplier: q.idSupplier }, cur), left: Number(x.left), status: x.status, daysLate: x.days_late })) };
    },
    async setDueDate(idInvoice, dueDate) {
      await call("set_invoice_due_date", { p_id_invoice: idInvoice, p_due_date: dueDate });
    },
    async addSupplier(requestKey, name, email) {
      return (await call<{ id: number }>("create_supplier", { p_request_key: requestKey, p_name: name, p_email: email })).id;
    },
    async updateSupplier(s, n) {
      await call("update_supplier", { p_id_supplier: s.id, p_name: n.name, p_email: n.email, p_is_active: n.isActive, p_is_deleted: n.removed });
    },
    async invoices(idSupplier) {
      const [list, { all: cur }] = await Promise.all([
        allPages((from) => rows<InvoiceRow[]>(client.from("invoice").select(INVOICE)
          .eq("id_supplier", idSupplier).order("created_at", { ascending: false }).order("id", { ascending: false }).range(from, from + PAGE - 1))),
        currencies(),
      ]);
      return list.map((r) => invoice(r, cur));
    },
    async invoice(id) {
      const [inv, discount, batches, money, { all: cur }] = await Promise.all([
        rows<InvoiceRow>(client.from("invoice").select(INVOICE).eq("id", id).single()),
        rows<{ type: "amount" | "percent"; value: number | string } | null>(client.from("invoice_discount").select("type, value").eq("id_invoice", id).maybeSingle()),
        // the cost columns are not readable from the table (COST READ RULE): read_costs gives them below
        allPages((from) => rows<{ id: number; id_product: number; quantity: number | string; item_left: number | string; expiry_date: string | null;
          created_at: string; product: { name: LocalText; unit: Unit; barcode: string | null } | { name: LocalText; unit: Unit; barcode: string | null }[] | null }[]>(
          client.from("product_finish").select("id, id_product, quantity, item_left, expiry_date, created_at, product:product!product_finish_product_fkey(name, unit, barcode)")
            .eq("id_invoice", id).order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id: number; type: InvoiceMoney["type"]; payment_method: InvoiceMoney["method"]; amount: number | string; id_currency: number;
          id_reversed_transaction: number | null; note: string | null; created_at: string }[]>(client.from("invoice_transaction")
          .select("id, type, payment_method, amount, id_currency, id_reversed_transaction, note, created_at").eq("id_invoice", id).order("id").range(from, from + PAGE - 1))),
        currencies(),
      ]);
      const reversed = new Set(money.map((m) => m.id_reversed_transaction).filter((x): x is number => x !== null));
      const ids = batches.map((b) => b.id);
      // the lines' returns (and the rows that cancel one), and, for a line still full, whether anything ever left it: a
      // stock out cancelled since leaves it full but used (BATCH_HAS_MOVEMENTS). A line not full was used for sure, so
      // its sales are never read: a can sold 300 times is 300 rows
      const full = batches.filter((b) => Number(b.item_left) === Number(b.quantity)).map((b) => b.id);
      type MoveRow = { id: number; id_product_finish: number; quantity: number | string; id_reversed_movement: number | null; note: string | null; created_at: string };
      const [costs, returned, fullMoves] = await Promise.all([
        batchCosts(ids),
        ids.length ? allPages((from) => rows<MoveRow[]>(client.from("product_finish_movement")
          .select("id, id_product_finish, quantity, id_reversed_movement, note, created_at").in("id_product_finish", ids)
          .eq("type", "returned_to_supplier").order("id").range(from, from + PAGE - 1))) : Promise.resolve([] as MoveRow[]),
        full.length ? allPages((from) => rows<{ id_product_finish: number }[]>(client.from("product_finish_movement")
          .select("id_product_finish").in("id_product_finish", full).order("id").range(from, from + PAGE - 1))) : Promise.resolve([]),
      ]);
      const undone = new Set(returned.map((m) => m.id_reversed_movement).filter((x): x is number => x !== null));
      const usedFull = new Set(fullMoves.map((m) => m.id_product_finish));
      return {
        invoice: invoice(inv, cur),
        discount: discount ? { type: discount.type, value: Number(discount.value) } : null,
        batches: batches.map((b) => ({ id: b.id, idProduct: b.id_product, name: one(b.product)?.name ?? {}, unit: one(b.product)?.unit ?? null,
          quantity: Number(b.quantity), left: Number(b.item_left), barcode: one(b.product)?.barcode ?? null,
          // a missing total (a shop PC before 0087): 3 decimals, as the database fills it
          totalCost: ((c) => (c ? c.total ?? Math.round(c.cost * Number(b.quantity) * 1000) / 1000 : null))(costs.get(b.id)), expiry: b.expiry_date, createdAt: new Date(b.created_at),
          used: Number(b.item_left) !== Number(b.quantity) || usedFull.has(b.id),
          returns: returned.filter((m) => m.id_product_finish === b.id && m.id_reversed_movement === null).map((m) => ({ id: m.id,
            quantity: Math.abs(Number(m.quantity)), note: m.note, cancelled: undone.has(m.id), createdAt: new Date(m.created_at) })) })),
        money: money.map((m) => ({ id: m.id, type: m.type, method: m.payment_method, amount: Math.abs(Number(m.amount)),
          currency: cur.find((c) => c.id === m.id_currency) ?? cur[0], note: m.note, isReversal: m.id_reversed_transaction !== null,
          cancelled: reversed.has(m.id), createdAt: new Date(m.created_at) })),
      };
    },
    async stockProducts() {
      const data = await allPages((from) => rows<{ id: number; name: LocalText; unit: Unit; barcode: string | null }[]>(client.from("product")
        .select("id, name, unit, barcode").eq("is_prepared", false).eq("is_deleted", false).order("id").range(from, from + PAGE - 1)));
      return data.map((p) => ({ id: p.id, name: p.name, unit: p.unit, barcode: p.barcode }));
    },
    async addInvoice(requestKey, idSupplier, idCurrency, dueDate = null) {
      return (await call<{ id_invoice: number }>("create_invoice", { p_request_key: requestKey, p_id_supplier: idSupplier, p_id_currency: idCurrency,
        p_due_date: dueDate })).id_invoice;
    },
    async addInvoiceWithStock(requestKey, idSupplier, idCurrency, dueDate, lines) {
      return (await call<{ id_invoice: number }>("create_invoice_with_stock", { p_request_key: requestKey, p_id_supplier: idSupplier,
        p_id_currency: idCurrency, p_due_date: dueDate, p_lines: lines.map(lineJson) })).id_invoice;
    },
    async receiveLines(requestKey, idInvoice, lines) {
      const r = await call<{ batches: { id_product: number; id_product_finish: number }[] }>("receive_stock_lines",
        { p_request_key: requestKey, p_id_invoice: idInvoice, p_lines: lines.map(lineJson) });
      return (r.batches ?? []).map((b) => ({ idProduct: b.id_product, idProductFinish: b.id_product_finish }));
    },
    async receive(requestKey, idInvoice, idProduct, quantity, totalCost, expiry) {
      await call("receive_stock", { p_request_key: requestKey, p_id_product: idProduct, p_quantity: quantity, p_total_cost: totalCost,
        p_source: "purchase", p_id_invoice: idInvoice, p_expiry_date: expiry });
    },
    async pay(requestKey, idInvoice, type, amount, idCurrency, method, note) {
      await call("record_invoice_payment", { p_request_key: requestKey, p_id_invoice: idInvoice, p_type: type, p_amount: amount,
        p_id_currency: idCurrency, p_payment_method: type === "write_off" ? null : method, p_note: note || null });
    },
    async cancelMoney(requestKey, id, note) {
      await call("cancel_invoice_transaction", { p_id_invoice_transaction: id, p_note: note || null, p_request_key: requestKey });
    },
    async setDiscount(idInvoice, d) { await call("set_discount", { p_id_reservation: null, p_id_invoice: idInvoice, p_type: d.type, p_value: d.value }); },
    async removeDiscount(requestKey, idInvoice) { await call("remove_discount", { p_id_reservation: null, p_id_invoice: idInvoice, p_request_key: requestKey }); },
  };
}
