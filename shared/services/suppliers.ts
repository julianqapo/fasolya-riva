// shared/services/suppliers.ts — what the Suppliers page needs from the database: the business's suppliers and what is
// still due to each (supplier, business_supplier_summary), their invoices (invoice, invoice_discount), the stock
// received on an invoice (product_finish) and the money paid on it (invoice_transaction), and the functions that change
// them (create_supplier, update_supplier, create_invoice, receive_stock, record_invoice_payment,
// cancel_invoice_transaction, set_discount, remove_discount). Money in each currency's smallest unit. The page knows
// only this interface; services.container.ts picks the real one (Supabase) or the pretend one (mock).
import type { Currency, Discount, PaymentMethod } from "./bills.ts";
import type { Unit } from "./menu.ts";
import type { LocalText } from "./text.ts";

/** A supplier. `due`: what is still owed to them over all their invoices, in the base currency. */
export type Supplier = { id: number; name: string; email: string | null; isActive: boolean; due: number };

/** An invoice, in its own currency. `paid`: what is settled so far (payments and write-offs, less refunds). */
export type Invoice = { id: number; number: number; idSupplier: number; currency: Currency; total: number; finalTotal: number;
  paid: number; isPaid: boolean; createdAt: Date };

/** One batch received on an invoice: the product, how many, and the total the supplier charged for it (invoice currency;
 *  null when this login may not see costs: COST READ RULE). */
export type InvoiceBatch = { id: number; idProduct: number; name: LocalText; unit: Unit | null; quantity: number; totalCost: number | null;
  expiry: string | null; createdAt: Date };

export type InvoiceMoneyType = "payment" | "refund" | "write_off";
/** A money row of an invoice. `cancelled`: a reversal row undid it. */
export type InvoiceMoney = { id: number; type: InvoiceMoneyType; method: PaymentMethod | null; amount: number; currency: Currency;
  note: string | null; isReversal: boolean; cancelled: boolean; createdAt: Date };

export type InvoiceDetail = { invoice: Invoice; discount: Discount | null; batches: InvoiceBatch[]; money: InvoiceMoney[] };

/** A product kept in stock (not made in the kitchen): only these are received on an invoice (PRODUCT_IS_PREPARED). */
export type StockProduct = { id: number; name: LocalText; unit: Unit };

export type SuppliersData = { base: Currency; currencies: Currency[]; suppliers: Supplier[] };

/** The Suppliers table's choices (list_suppliers, TABLE READ RULE). */
export type SupplierSort = "name" | "email" | "invoices" | "due";
export type SupplierQuery = { search: string; sort: SupplierSort; descending: boolean; offset: number };
/** One row of the table: the supplier, and how many invoices it has (null without a money permission). */
export type SupplierRow = Supplier & { invoices: number | null };
/** One page: up to 50 suppliers, how many match, what is owed to all of them (null without a money permission). */
export type SupplierPage = { rows: SupplierRow[]; total: number; due: number | null; moneySeen: boolean };

/** The page list_suppliers answers, from every supplier (with its invoices count): for the pretend service and its tests. */
export function supplierPage(all: SupplierRow[], q: SupplierQuery): SupplierPage {
  const needle = q.search.trim().toLowerCase();
  const shown = all.filter((s) => !needle || s.name.toLowerCase().includes(needle) || (s.email ?? "").toLowerCase().includes(needle));
  const key = (s: SupplierRow): string | number | null => ({ name: s.name, email: s.email || null, invoices: s.invoices, due: s.due })[q.sort];
  const sorted = [...shown].sort((a, b) => {
    const ka = key(a), kb = key(b);
    if (ka === null || kb === null) return ka === kb ? a.id - b.id : ka === null ? 1 : -1;
    const c = typeof ka === "number" ? ka - (kb as number) : String(ka).localeCompare(String(kb));
    return c !== 0 ? (q.descending ? -c : c) : a.id - b.id;
  });
  return { rows: sorted.slice(q.offset, q.offset + 50), total: shown.length, due: shown.reduce((n, s) => n + s.due, 0), moneySeen: true };
}

export interface SuppliersDb {
  /** The suppliers still in use (removed ones left out), those owed money first, and the currencies. */
  load(): Promise<SuppliersData>;
  /** The base currency and the currencies in use, without the suppliers: the Suppliers page's windows. */
  currencies(): Promise<Pick<SuppliersData, "base" | "currencies">>;
  /** One page of the Suppliers table, sorted, searched and counted by the database (list_suppliers, TABLE READ RULE).
   *  Errors: NO_PERMISSION (sort by invoices or what is owed without a money permission), INVALID_VALUE. */
  page(q: SupplierQuery): Promise<SupplierPage>;
  /** Errors: INVALID_VALUE (a name is 1 to 200 characters), NO_PERMISSION. */
  addSupplier(requestKey: string, name: string, email: string | null): Promise<number>;
  /** Errors: NOT_FOUND, INVALID_VALUE. */
  updateSupplier(s: Supplier, next: { name: string; email: string | null; isActive: boolean; removed: boolean }): Promise<void>;
  /** The supplier's invoices, newest first. */
  invoices(idSupplier: number): Promise<Invoice[]>;
  invoice(id: number): Promise<InvoiceDetail>;
  stockProducts(): Promise<StockProduct[]>;
  /** Opens an invoice in one currency, at today's rate. Errors: NOT_FOUND (an inactive supplier), RATE_MISSING. */
  addInvoice(requestKey: string, idSupplier: number, idCurrency: number): Promise<number>;
  /** One batch on the invoice: the total from the supplier's paper (MINIMUM INPUT RULE: only the user knows it).
   *  Errors: PRODUCT_IS_PREPARED, NEGATIVE_VALUE, NOT_FOUND, INVALID_VALUE. */
  receive(requestKey: string, idInvoice: number, idProduct: number, quantity: number, totalCost: number, expiry: string | null): Promise<void>;
  /** Errors: NEGATIVE_VALUE, INVALID_VALUE (a method for a write-off, none for money), OVERPAY, REFUND_TOO_BIG,
   *  INSUFFICIENT_FUNDS (not enough cash in the drawer), RATE_MISSING. */
  pay(requestKey: string, idInvoice: number, type: InvoiceMoneyType, amount: number, idCurrency: number, method: PaymentMethod | null,
    note: string | null): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, NOT_FOUND. */
  cancelMoney(id: number, note: string): Promise<void>;
  /** Errors: NEGATIVE_VALUE, INVALID_VALUE (a percent above 100 or not whole), OVERPAY. */
  setDiscount(idInvoice: number, discount: Discount): Promise<void>;
  removeDiscount(idInvoice: number): Promise<void>;
}

/** What is still to pay on an invoice, in its currency; never below 0. */
export const invoiceLeft = (i: { finalTotal: number; paid: number }) => Math.max(0, i.finalTotal - i.paid);
