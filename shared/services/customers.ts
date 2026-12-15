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

export interface CustomersDb {
  /** The business's currencies in use, the base one marked: a debt can be paid in any of them (CURRENCY RULE). With
   *  alsoTurnedOff, every one, also those the owner turned off later: for a page that shows old rows in their own currency. */
  currencies(alsoTurnedOff?: boolean): Promise<Currency[]>;
  /** The owner's rate of each other currency into the base, as text (fn_current_rate reads the same rows): the pay window
   *  works out the change from it (toBase). A currency without a rate is missing. */
  rates(): Promise<Record<number, string>>;
  /** The customers still in use, those who owe first (the Bill's "put it on a customer" window). */
  list(): Promise<Customer[]>;
  /** One page of the Customers table, filtered, sorted, searched and counted by the database (list_customers, TABLE READ
   *  RULE). Errors: NO_PERMISSION (DEBT CUSTOMER READ RULE), INVALID_VALUE. */
  page(q: CustomerQuery): Promise<CustomerPage>;
  /** Finds the customer with this phone, or adds one under a name no other customer has, capitals ignored (CUSTOMER NAME
   *  RULE). Errors: CUSTOMER_NAME_TAKEN, INVALID_VALUE, NO_PERMISSION. */
  findOrAdd(name: string, phone: string | null): Promise<number>;
  /** Errors: CUSTOMER_HAS_DEBT (removing someone who owes), CUSTOMER_NAME_TAKEN (another customer's name), INVALID_VALUE,
   *  NOT_FOUND. */
  update(c: Customer, next: { name: string; phone: string | null; note: string | null; isActive: boolean; removed: boolean }): Promise<void>;
  /** The bills this customer still owes on. */
  debts(idCustomer: number): Promise<CustomerDebt[]>;
  /** `change`: cash given back with it (CHANGE GIVEN BACK RULE, 0258), its amount and currency; none when left out.
   *  Errors: DEBT_OVERPAY (what stays is more than is owed), CHANGE_NEEDS_CASH, INSUFFICIENT_FUNDS (the drawer cannot give
   *  the change), NEGATIVE_VALUE, INVALID_VALUE (change worth as much as the money handed over), RATE_MISSING, NO_PERMISSION. */
  payDebt(requestKey: string, idCustomer: number, idBill: number, amount: number, idCurrency: number, method: PaymentMethod,
    change?: { amount: number; idCurrency: number }): Promise<void>;
  /** Errors: NOTE_REQUIRED, DEBT_OVERPAY, NEGATIVE_VALUE, NO_PERMISSION. */
  writeOff(requestKey: string, idCustomer: number, idBill: number, amount: number, note: string): Promise<void>;
}
