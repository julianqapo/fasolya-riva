// shared/services/suppliers.ts — what the Suppliers page and a supplier's page need from the database: the business's
// suppliers and what is still due to each (supplier, business_supplier_summary), their invoices (invoice, invoice_discount;
// a supplier's page through list_supplier_invoices), the stock
// received on an invoice (product_finish) with what was returned from it (product_finish_movement) and the money paid on it
// (invoice_transaction), and the functions that change
// them (create_supplier, update_supplier, create_invoice, create_invoice_with_stock, set_invoice_due_date, receive_stock,
// receive_stock_lines, record_invoice_payment,
// cancel_invoice_transaction, set_discount, remove_discount). Money is a plain number in its currency (MONEY IS A NUMBER RULE). The page knows
// only this interface; services.container.ts gives it the Supabase one.
import type { Currency, Discount, PaymentMethod } from "./bills.ts";
import type { Unit } from "./menu.ts";
import type { LocalText } from "./text.ts";

/** A supplier. `due`: what is still owed to them over all their invoices, in the base currency. */
export type Supplier = { id: number; name: string; email: string | null; isActive: boolean; due: number };

/** An invoice, in its own currency. `paid`: what is settled so far (payments and write-offs, less refunds). `dueDate`: the
 *  day the supplier wants to be paid by, "YYYY-MM-DD", or null (invoice.due_date, 0322). */
export type Invoice = { id: number; number: number; idSupplier: number; currency: Currency; total: number; finalTotal: number;
  paid: number; isPaid: boolean; createdAt: Date; dueDate: string | null };

/** An invoice's state on a supplier's page (list_supplier_invoices): overdue (not paid, its day passed in the business's
 *  own today), open (not paid, not overdue) or paid. */
export type InvoiceStatus = "overdue" | "open" | "paid";
export type InvoiceFilter = "all" | InvoiceStatus;
export type InvoiceSort = "number" | "date" | "due" | "status" | "total" | "paid" | "left";
export type InvoiceQuery = { idSupplier: number; filter: InvoiceFilter; sort: InvoiceSort; descending: boolean; offset: number };
/** One row of a supplier's invoices: `left` what is still to pay (never below 0), `daysLate` only when overdue. */
export type InvoiceRow = Invoice & { left: number; status: InvoiceStatus; daysLate: number | null };
/** One page of a supplier's invoices, and the supplier's totals in the base currency over every invoice, whatever the
 *  filter: bought, paid (payments and write-offs, less refunds), due (what the business owes them), overdueDue. */
export type InvoicePage = { rows: InvoiceRow[]; total: number; today: string; counts: Record<InvoiceFilter, number>;
  bought: number; paid: number; due: number; overdueDue: number };

/** One batch received on an invoice: the product, how many, and the total the supplier charged for it (invoice currency;
 *  null when this login may not see costs: COST READ RULE). */
export type InvoiceBatch = { id: number; idProduct: number; name: LocalText; unit: Unit | null; quantity: number; totalCost: number | null;
  expiry: string | null; createdAt: Date;
  /** How many of the batch are still in stock (product_finish.item_left), and the product's barcode (product.barcode). */
  left: number; barcode: string | null;
  /** Anything ever left the batch (a product_finish_movement row, even one cancelled since): delete_unused_batch then refuses
   *  it (BATCH_HAS_MOVEMENTS), so Delete is faded. Example: 2 of 10 kg rice damaged, then cancelled: 10 of 10 again, but used. */
  used: boolean;
  /** What was given back to the supplier from it (record_return_to_supplier), oldest first, each saying if it was cancelled. */
  returns: LineReturn[] };

/** One return of an invoice's line to the supplier (product_finish_movement.type 'returned_to_supplier'). `cancelled`: a
 *  reversal row (cancel_movement) undid it, so the units are back in stock and back on the invoice. */
export type LineReturn = { id: number; quantity: number; note: string | null; cancelled: boolean; createdAt: Date };

export type InvoiceMoneyType = "payment" | "refund" | "write_off";
/** A money row of an invoice. `cancelled`: a reversal row undid it. */
export type InvoiceMoney = { id: number; type: InvoiceMoneyType; method: PaymentMethod | null; amount: number; currency: Currency;
  note: string | null; isReversal: boolean; cancelled: boolean; createdAt: Date };

export type InvoiceDetail = { invoice: Invoice; discount: Discount | null; batches: InvoiceBatch[]; money: InvoiceMoney[] };

/** A product kept in stock (not made in the kitchen): only these are received on an invoice (PRODUCT_IS_PREPARED). */
export type StockProduct = { id: number; name: LocalText; unit: Unit; barcode: string | null };

/** One line of a supplier's paper (INVOICE LINES RULE, 0323): a known product or a new one (its name, menu section and
 *  unit), how many, the total the supplier charged for it (BATCH TOTAL RULE), its expiry ("YYYY-MM-DD") and the barcode on
 *  its box, saved on the product. */
export type InvoiceLine = {
  product: { id: number } | { name: LocalText; idMenu: number; unit: Unit };
  quantity: number; total: number; expiry: string | null; barcode: string | null;
};

export type SuppliersData = { base: Currency; currencies: Currency[]; suppliers: Supplier[] };

/** The Suppliers table's choices (list_suppliers, TABLE READ RULE). */
export type SupplierSort = "name" | "email" | "invoices" | "due";
export type SupplierQuery = { search: string; sort: SupplierSort; descending: boolean; offset: number };
/** One row of the table: the supplier, and how many invoices it has (null without a money permission). */
export type SupplierRow = Supplier & { invoices: number | null };
/** One page: up to 50 suppliers, how many match, what is owed to all of them (null without a money permission). */
export type SupplierPage = { rows: SupplierRow[]; total: number; due: number | null; moneySeen: boolean };

export interface SuppliersDb {
  /** The suppliers still in use (removed ones left out), those owed money first, and the currencies. */
  load(): Promise<SuppliersData>;
  /** The base currency and the currencies in use, without the suppliers: the Suppliers page's windows. */
  currencies(): Promise<Pick<SuppliersData, "base" | "currencies">>;
  /** One page of the Suppliers table, sorted, searched and counted by the database (list_suppliers, TABLE READ RULE).
   *  Errors: NO_PERMISSION (sort by invoices or what is owed without a money permission), INVALID_VALUE. */
  page(q: SupplierQuery): Promise<SupplierPage>;
  /** Errors: INVALID_VALUE (a name is 1 to 200 characters), EMAIL_TAKEN (another supplier has this email), NO_PERMISSION. */
  addSupplier(requestKey: string, name: string, email: string | null): Promise<number>;
  /** Errors: NOT_FOUND, INVALID_VALUE, EMAIL_TAKEN (another supplier has this email), and on a removal SUPPLIER_OWED (the
   *  business still owes them) or SUPPLIER_OWES_US (they owe it back): REMOVED SUPPLIER RULE, 0259. */
  updateSupplier(s: Supplier, next: { name: string; email: string | null; isActive: boolean; removed: boolean }): Promise<void>;
  /** One supplier, with what is owed to them (a supplier's page). Errors: NOT_FOUND (none in this business, or removed). */
  supplier(id: number): Promise<Supplier>;
  /** One page of a supplier's invoices, filtered, sorted and counted by the database (list_supplier_invoices, TABLE READ
   *  RULE). Errors: NO_PERMISSION (no supplier money permission), NOT_FOUND, INVALID_VALUE. */
  invoicePage(q: InvoiceQuery): Promise<InvoicePage>;
  /** Sets, moves or clears an invoice's due day ("YYYY-MM-DD" or null). Errors: NOT_FOUND, INVALID_VALUE (a day outside 2000
   *  to 2199), SUPPLIER_REMOVED, NO_PERMISSION. */
  setDueDate(idInvoice: number, dueDate: string | null): Promise<void>;
  /** The supplier's invoices, newest first. */
  invoices(idSupplier: number): Promise<Invoice[]>;
  /** One invoice with its discount, its lines (each with its returns and whether anything ever left it) and its money. Its
   *  lines are corrected, returned or deleted with the stock functions (InventoryDb: correct, loss "returned_to_supplier",
   *  removeBatch, cancelMovement), from the invoice on the supplier's page (owner, 2026-12-19). */
  invoice(id: number): Promise<InvoiceDetail>;
  stockProducts(): Promise<StockProduct[]>;
  /** Opens an invoice in one currency, at today's rate, with its due day ("YYYY-MM-DD") or none. Errors: NOT_FOUND (an
   *  inactive supplier), RATE_MISSING, INVALID_VALUE (a day outside 2000 to 2199). */
  addInvoice(requestKey: string, idSupplier: number, idCurrency: number, dueDate?: string | null): Promise<number>;
  /** A supplier's whole paper in one go: the invoice and every line on it, all or nothing (create_invoice_with_stock).
   *  Returns the invoice. Errors: NOT_FOUND (an inactive supplier, a product or section gone), RATE_MISSING, INVALID_VALUE,
   *  NEGATIVE_VALUE, NAME_REQUIRED, NO_PERMISSION (a new product without the menu permission), PRODUCT_IS_PREPARED,
   *  BARCODE_INVALID, BARCODE_TAKEN, PRODUCT_HAS_BARCODE, NUMBER_TOO_BIG, QUANTITY_DECIMALS, AMOUNT_DECIMALS. */
  addInvoiceWithStock(requestKey: string, idSupplier: number, idCurrency: number, dueDate: string | null, lines: InvoiceLine[]): Promise<number>;
  /** More lines on an invoice already open, all or nothing (receive_stock_lines); returns each line's product (a new one too)
   *  and batch, in the order sent. Errors: those of addInvoiceWithStock, SUPPLIER_REMOVED (a removed supplier's invoice). */
  receiveLines(requestKey: string, idInvoice: number, lines: InvoiceLine[]): Promise<{ idProduct: number; idProductFinish: number }[]>;
  /** One batch on the invoice: the total from the supplier's paper (MINIMUM INPUT RULE: only the user knows it).
   *  Errors: PRODUCT_IS_PREPARED, NEGATIVE_VALUE, NOT_FOUND, INVALID_VALUE, SUPPLIER_REMOVED (a removed supplier's invoice). */
  receive(requestKey: string, idInvoice: number, idProduct: number, quantity: number, totalCost: number, expiry: string | null): Promise<void>;
  /** Errors: NEGATIVE_VALUE, INVALID_VALUE (a method for a write-off, none for money), OVERPAY, REFUND_TOO_BIG,
   *  INSUFFICIENT_FUNDS (not enough cash in the drawer), RATE_MISSING, SUPPLIER_REMOVED (a removed supplier's invoice). */
  pay(requestKey: string, idInvoice: number, type: InvoiceMoneyType, amount: number, idCurrency: number, method: PaymentMethod | null,
    note: string | null): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, NOT_FOUND, REQUEST_KEY_REUSED, SUPPLIER_REMOVED. The same
   *  key again ("Try again" after a lost reply) returns the first result instead of ALREADY_CANCELLED (0248). */
  cancelMoney(requestKey: string, id: number, note: string): Promise<void>;
  /** Errors: NEGATIVE_VALUE, INVALID_VALUE (a percent above 100 or not whole), OVERPAY. */
  setDiscount(idInvoice: number, discount: Discount): Promise<void>;
  /** Errors: NOT_FOUND (no discount), REQUEST_KEY_REUSED. The same key again returns the first result instead of "no
   *  discount" (0251). */
  removeDiscount(requestKey: string, idInvoice: number): Promise<void>;
}


/** What is still to pay on an invoice, in its currency; never below 0. */
export const invoiceLeft = (i: { finalTotal: number; paid: number }) => Math.max(0, i.finalTotal - i.paid);
