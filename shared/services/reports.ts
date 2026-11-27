// shared/services/reports.ts — what the Reports page needs from the database: sales from the closed bills of a period
// that had something on them (an empty bill opened by mistake is not a sale)
// (reservation: final totals in the base currency), the running totals per currency (business_summary: cash in the
// drawer, tips, owed to suppliers, owed by customers) and the month-end snapshots (monthly_business_summary_snapshot).
// Reads only. The page knows only this interface.
import type { Currency } from "./bills.ts";

export type Totals = { currency: Currency; balance: number; tips: number; debt: number; customerDebt: number };
export type Sales = { bills: number; total: number; discounts: number };
export type MonthSnapshot = { month: string; currency: Currency; balance: number; debt: number; customerDebt: number; tips: number };
export type ReportsData = { base: Currency; sales: Sales; totals: Totals[]; months: MonthSnapshot[] };

export interface ReportsDb {
  /** Sales of the bills closed since `from` (base currency), today's totals, and the last 12 month-ends. */
  load(from: Date): Promise<ReportsData>;
}
