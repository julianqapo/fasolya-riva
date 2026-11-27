// shared/services/supabase/reports.ts — the Reports service on the cloud: reads the closed bills of a period, the
// running totals per currency and the month-end snapshots (their read policies limit them to the login's business and
// view_reports). Profit is a cost column (COST READ RULE): this service never reads it.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Currency } from "../bills.ts";
import type { ReportsDb } from "../reports.ts";
import { caller } from "./rpc.ts";

type CurrencyRow = { id: number; code: string; symbol: string; decimal_places: number; is_base: boolean };
const currency = (c: CurrencyRow): Currency => ({ id: c.id, code: c.code, symbol: c.symbol, decimals: c.decimal_places, isBase: c.is_base });

export function supabaseReports(client: SupabaseClient, onLoginGone: (code: string) => void): ReportsDb {
  const { rows } = caller(client, onLoginGone);
  return {
    async load(from) {
      const [cur, bills, summary, months] = await Promise.all([
        rows<CurrencyRow[]>(client.from("currency").select("id, code, symbol, decimal_places, is_base").order("id")),
        // shortcut: sums at most 5,000 bills in the browser; upgrade to a database report function when a period holds more
        rows<{ total: number | string; final_total: number | string }[]>(client.from("reservation").select("total, final_total")
          .eq("is_discharged", true).gt("total", 0).gte("created_at", from.toISOString()).limit(5000)),   // an empty bill is not a sale
        rows<{ id_currency: number; balance: number | string; tips: number | string; debt: number | string; customer_debt: number | string }[]>(
          client.from("business_summary").select("id_currency, balance, tips, debt, customer_debt")),
        rows<{ id_currency: number; period_month: string; balance: number | string; debt: number | string; customer_debt: number | string; tips: number | string }[]>(
          client.from("monthly_business_summary_snapshot").select("id_currency, period_month, balance, debt, customer_debt, tips")
            .order("period_month", { ascending: false }).limit(48)),
      ]);
      const list = cur.map(currency);
      const base = list.find((c) => c.isBase) ?? list[0];
      const of = (id: number) => list.find((c) => c.id === id) ?? base;
      return {
        base,
        sales: { bills: bills.length, total: bills.reduce((s, b) => s + Number(b.final_total), 0),
          discounts: bills.reduce((s, b) => s + Number(b.total) - Number(b.final_total), 0) },
        totals: summary.map((t) => ({ currency: of(t.id_currency), balance: Number(t.balance), tips: Number(t.tips), debt: Number(t.debt),
          customerDebt: Number(t.customer_debt) })).sort((a, b) => Number(b.currency.isBase) - Number(a.currency.isBase)),
        months: months.map((m) => ({ month: m.period_month, currency: of(m.id_currency), balance: Number(m.balance), debt: Number(m.debt),
          customerDebt: Number(m.customer_debt), tips: Number(m.tips) })),
      };
    },
  };
}
