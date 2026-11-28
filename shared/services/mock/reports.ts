// shared/services/mock/reports.ts — pretend report figures, so the Reports page can be built with no database (CLAUDE.md
// section 5): sales grow with the length of the period asked for, and three month-ends, paged as the database pages them.
import type { Currency } from "../bills.ts";
import { monthPage, type ReportsDb } from "../reports.ts";

const IQD: Currency = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };
const USD: Currency = { id: 2, code: "USD", symbol: "$", decimals: 2, isBase: false };

export function mockReports({ delayMs = 300, now = () => Date.now() }: { delayMs?: number; now?: () => number } = {}): ReportsDb {
  return {
    load: (from) => new Promise((resolve) => setTimeout(() => {
      const days = Math.max(1, Math.ceil((now() - from.getTime()) / 86_400_000));
      resolve({
        base: IQD,
        sales: { bills: 38 * days, total: 1_265_000 * days, discounts: 22_000 * days },
        totals: [{ currency: IQD, balance: 340_000, tips: 18_000, debt: 76_000, customerDebt: 40_500 }, { currency: USD, balance: 5_000, tips: 0, debt: 3_000, customerDebt: 0 }],
        suppliersOwed: 3, customersOwing: 2,
      });
    }, delayMs)),
    months: (q) => new Promise((resolve) => setTimeout(() => resolve(monthPage(["2026-10-01", "2026-09-01", "2026-08-01"].map((month, i) =>
      ({ month, currency: IQD, balance: 280_000 + i * 40_000, debt: 90_000 - i * 10_000, customerDebt: 35_000, tips: 12_000 })), q)), delayMs)),
  };
}
