// shared/services/reports.ts — what the Reports page needs from the database: sales from the closed bills of a period
// that had something on them (an empty bill opened by mistake is not a sale)
// (reservation: final totals in the base currency), the running totals per currency (business_summary: cash in the
// drawer, tips, owed to suppliers, owed by customers), how many suppliers and customers are owed, and the month-end
// snapshots (list_month_ends).
// Reads only. The page knows only this interface.
import type { Currency } from "./bills.ts";

export type Totals = { currency: Currency; balance: number; tips: number; debt: number; customerDebt: number };
export type Sales = { bills: number; total: number; discounts: number };
export type MonthSnapshot = { month: string; currency: Currency; balance: number; debt: number; customerDebt: number; tips: number };
/** suppliersOwed: how many suppliers the business owes; customersOwing: how many customers owe it (each null when the
 *  login may not read that list). */
export type ReportsData = { base: Currency; sales: Sales; totals: Totals[]; suppliersOwed: number | null; customersOwing: number | null };

/** The month-end table: the column sorted by and the rows already shown. */
export type MonthSort = "month" | "cash" | "debt" | "tips" | "customer_debt";
export type MonthQuery = { sort: MonthSort; descending: boolean; offset: number };
export type MonthPage = { rows: MonthSnapshot[]; total: number };

/** The page list_month_ends answers, from every snapshot: for the pretend service and its tests. */
export function monthPage(all: MonthSnapshot[], q: MonthQuery): MonthPage {
  const key = (m: MonthSnapshot) => ({ month: 0, cash: m.balance, debt: m.debt, tips: m.tips, customer_debt: m.customerDebt })[q.sort];
  const sorted = [...all].sort((a, b) => {
    const c = key(a) - key(b) || a.month.localeCompare(b.month);
    return q.descending ? -c : c || a.currency.id - b.currency.id;
  });
  return { rows: sorted.slice(q.offset, q.offset + 50), total: all.length };
}

export interface ReportsDb {
  /** Sales of the bills closed since `from` (base currency), today's totals, and how many suppliers and customers are owed. */
  load(from: Date): Promise<ReportsData>;
  /** One page of the month-end table, sorted and counted by the database (list_month_ends, TABLE READ RULE).
   *  Errors: NO_PERMISSION, INVALID_VALUE. */
  months(q: MonthQuery): Promise<MonthPage>;
}
