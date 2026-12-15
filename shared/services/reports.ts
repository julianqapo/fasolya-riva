// shared/services/reports.ts — what the Reports page needs from the database: sales of a period, counted by
// report_period_sales (how many closed bills had something on them, their total and their discounts; an empty bill
// opened by mistake is not a sale), the running totals per currency (business_summary: cash in the
// drawer, tips, owed to suppliers, owed by customers), how many suppliers and customers are owed, and the month-end
// snapshots (list_month_ends); and what is owed now, for the Dashboard (read_owed).
// Reads only. The page knows only this interface.
import type { Currency } from "./bills.ts";

export type Totals = { currency: Currency; balance: number; tips: number; debt: number; customerDebt: number };
export type Sales = { bills: number; total: number; discounts: number };
export type MonthSnapshot = { month: string; currency: Currency; balance: number; debt: number; customerDebt: number; tips: number };
/** suppliersOwed: how many suppliers the business owes; customersOwing: how many customers owe it (each null when the
 *  login may not read that list). */
export type ReportsData = { base: Currency; sales: Sales; totals: Totals[]; suppliersOwed: number | null; customersOwing: number | null };

/** What is owed now, in the base currency (read_owed, 0354): to suppliers (`overdue` invoices past their due day, `overdueDue` what
 *  they still owe) and by customers (`bills` unpaid, over `customers`). A part is null when this login may not see it. */
export type Owed = { base: Currency; suppliers: { due: number; overdueDue: number; overdue: number } | null;
  customers: { owed: number; customers: number; bills: number } | null };

/** The month-end table: the column sorted by and the rows already shown. */
export type MonthSort = "month" | "cash" | "debt" | "tips" | "customer_debt";
export type MonthQuery = { sort: MonthSort; descending: boolean; offset: number };
export type MonthPage = { rows: MonthSnapshot[]; total: number };

export interface ReportsDb {
  /** Sales of the bills closed since `from` (base currency), today's totals, and how many suppliers and customers are owed. */
  load(from: Date): Promise<ReportsData>;
  /** What is owed to suppliers and by customers now, for the Dashboard, counted by the database (read_owed). */
  owed(): Promise<Owed>;
  /** One page of the month-end table, sorted and counted by the database (list_month_ends, TABLE READ RULE).
   *  Errors: NO_PERMISSION, INVALID_VALUE. */
  months(q: MonthQuery): Promise<MonthPage>;
}
