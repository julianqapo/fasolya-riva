// shared/services/expenses.ts — what the Expenses page needs from the database: the kinds of expense
// (expenditure_type), the expenses (expenditure, read through list_expenses), the cash in the drawer and the staff's tips per currency
// (business_summary), the cash put in or taken out (add_take_money), and the functions that change them
// (create_expenditure_type, update_expenditure_type, record_expenditure, cancel_expenditure, record_add_take_money,
// cancel_add_take_money). Money is a plain number in its currency (MONEY IS A NUMBER RULE). The page knows only this interface.
import type { Currency, PaymentMethod } from "./bills.ts";

export type ExpenseType = { id: number; name: string };
/** An expense. `cancelled`: a reversal row undid it (the reversal rows themselves are left out). */
export type Expense = { id: number; idType: number; amount: number; currency: Currency; method: PaymentMethod; recipient: string | null;
  note: string | null; cancelled: boolean; createdAt: Date };
/** Cash in the drawer in one currency, and the staff's tips not yet handed out in that currency (cash, card or transfer). */
export type Drawer = { currency: Currency; balance: number; tips: number };
/** Cash put in (amount > 0) or taken out (< 0), always cash; a tip payout (isTipPayout) may be cash, card or transfer (0444). */
export type CashMove = { id: number; amount: number; currency: Currency; isTipPayout: boolean; method: PaymentMethod; note: string | null; cancelled: boolean; createdAt: Date };

export type ExpensesData = { base: Currency; currencies: Currency[]; types: ExpenseType[]; drawer: Drawer[]; moves: CashMove[] };

export type ExpenseSort = "date" | "kind" | "recipient" | "method" | "amount";
export type ExpenseQuery = { sort: ExpenseSort; descending: boolean; offset: number };
/** One row of the table: the expense and its kind's name (a removed kind keeps its name). */
export type ExpenseRow = Expense & { kind: string };
/** One page: up to 50 expenses, how many there are, and what this month's expenses not cancelled come to (base currency). */
export type ExpensePage = { rows: ExpenseRow[]; total: number; month: number };

/** What the person records for an expense (MINIMUM INPUT RULE: never a rate or a staff member's own id). */
export type ExpenseInput = { idType: number; amount: number; idCurrency: number; method: PaymentMethod; recipient: string; note: string | null };

export interface ExpensesDb {
  /** The kinds, the latest 200 cash moves (newest first), and the drawer per currency. */
  load(): Promise<ExpensesData>;
  /** One page of the Expenses table, sorted and counted by the database (list_expenses, TABLE READ RULE).
   *  Errors: NO_PERMISSION, INVALID_VALUE. */
  page(q: ExpenseQuery): Promise<ExpensePage>;
  /** Errors: INVALID_VALUE (a name 1–200 characters, not used by another kind). */
  addType(requestKey: string, name: string): Promise<number>;
  /** Errors: INVALID_VALUE, NOT_FOUND. */
  updateType(t: ExpenseType, name: string, removed: boolean): Promise<void>;
  /** Errors: NOT_FOUND (a removed kind), NEGATIVE_VALUE, INVALID_VALUE (no receiver), INSUFFICIENT_FUNDS (cash), RATE_MISSING. */
  addExpense(requestKey: string, e: ExpenseInput): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, INSUFFICIENT_FUNDS, NOT_FOUND, REQUEST_KEY_REUSED. The same
   *  key again ("Try again" after a lost reply) returns the first result instead of ALREADY_CANCELLED (0248). */
  cancelExpense(requestKey: string, id: number, note: string): Promise<void>;
  /** amount > 0 puts cash in, < 0 takes it out (always cash); tip payouts may be cash, card or transfer (default "cash").
   *  Errors: INVALID_VALUE (0, tips put in, or non-tip non-cash), INSUFFICIENT_FUNDS (cash), TIPS_EXCEEDED. */
  moveCash(requestKey: string, amount: number, idCurrency: number, isTipPayout: boolean, note: string | null, method?: PaymentMethod): Promise<void>;
  /** Errors: ALREADY_CANCELLED, ALREADY_A_REVERSAL, INSUFFICIENT_FUNDS, TIPS_EXCEEDED, NOT_FOUND, REQUEST_KEY_REUSED. The same
   *  key again ("Try again" after a lost reply) returns the first result instead of ALREADY_CANCELLED (0248). */
  cancelCash(requestKey: string, id: number, note: string): Promise<void>;
}
