// shared/services/customers.ts — what the Customers page (and a bill closed on debt) needs from the database: the
// business's own customers (business_customer) with what each still owes, the bills that debt comes from
// (reservation_transaction: debt, debt_payment, debt_write_off), and the functions that change them
// (find_or_create_business_customer, update_business_customer, record_debt_payment, write_off_debt).
import type { Currency, PaymentMethod } from "./bills.ts";

export type Customer = { id: number; name: string; phone: string | null; note: string | null; debt: number; isActive: boolean };

/** What one bill still owes for this customer (base currency), and when the debt was made. */
export type CustomerDebt = { idBill: number; owed: number; since: Date };

/** The Customers table's choices (list_customers, TABLE READ RULE): which customers, a search, a column and its way. */
export type CustomerFilter = "all" | "owe" | "off";
export type CustomerSort = "name" | "phone" | "note" | "debt";
export type CustomerQuery = { filter: CustomerFilter; search: string; sort: CustomerSort; descending: boolean; offset: number };
/** One page of the table: up to 50 customers, how many match, the counts per filter (search applied) and what every
 *  matching customer owes together (base currency). */
export type CustomerPage = { rows: Customer[]; total: number; counts: Record<CustomerFilter, number>; owed: number };
export const CUSTOMER_PAGE = 50;

/** The page list_customers answers, worked out from every customer: for the pretend service and its tests. */
export function customerPage(all: Customer[], q: CustomerQuery): CustomerPage {
  const needle = q.search.trim().toLowerCase();
  const found = all.filter((c) => !needle || c.name.toLowerCase().includes(needle) || (c.phone ?? "").includes(needle));
  const shown = found.filter((c) => q.filter === "all" || (q.filter === "owe" ? c.debt > 0 : !c.isActive));
  const key = (c: Customer): string | number | null => ({ name: c.name, phone: c.phone, note: c.note || null, debt: c.debt })[q.sort];
  const sorted = [...shown].sort((a, b) => {
    const ka = key(a), kb = key(b);
    if (ka === null || kb === null) return ka === kb ? a.id - b.id : ka === null ? 1 : -1;
    const c = typeof ka === "number" ? ka - (kb as number) : String(ka).localeCompare(String(kb));
    return c !== 0 ? (q.descending ? -c : c) : a.id - b.id;
  });
  return { rows: sorted.slice(q.offset, q.offset + CUSTOMER_PAGE), total: shown.length,
    counts: { all: found.length, owe: found.filter((c) => c.debt > 0).length, off: found.filter((c) => !c.isActive).length },
    owed: found.reduce((n, c) => n + c.debt, 0) };
}

export interface CustomersDb {
  /** The business's currencies in use, the base one marked: a debt can be paid in any of them (CURRENCY RULE). */
  currencies(): Promise<Currency[]>;
  /** The customers still in use, those who owe first (the Bill's "put it on a customer" window). */
  list(): Promise<Customer[]>;
  /** One page of the Customers table, filtered, sorted, searched and counted by the database (list_customers, TABLE READ
   *  RULE). Errors: NO_PERMISSION (DEBT CUSTOMER READ RULE), INVALID_VALUE. */
  page(q: CustomerQuery): Promise<CustomerPage>;
  /** Finds the customer with this phone, or adds one. Errors: INVALID_VALUE, NO_PERMISSION. */
  findOrAdd(name: string, phone: string | null): Promise<number>;
  /** Errors: CUSTOMER_HAS_DEBT (removing someone who owes), INVALID_VALUE, NOT_FOUND. */
  update(c: Customer, next: { name: string; phone: string | null; note: string | null; isActive: boolean; removed: boolean }): Promise<void>;
  /** The bills this customer still owes on. */
  debts(idCustomer: number): Promise<CustomerDebt[]>;
  /** Errors: DEBT_OVERPAY, NEGATIVE_VALUE, INVALID_VALUE, RATE_MISSING, NO_PERMISSION. */
  payDebt(requestKey: string, idCustomer: number, idBill: number, amount: number, idCurrency: number, method: PaymentMethod): Promise<void>;
  /** Errors: NOTE_REQUIRED, DEBT_OVERPAY, NEGATIVE_VALUE, NO_PERMISSION. */
  writeOff(requestKey: string, idCustomer: number, idBill: number, amount: number, note: string): Promise<void>;
}
