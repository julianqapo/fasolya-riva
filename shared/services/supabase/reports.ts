// shared/services/supabase/reports.ts — the Reports service on the cloud: reads the closed bills of a period, the
// running totals per currency, how many suppliers and customers are owed (their read policies limit them to the login's
// business and permissions), and the month-end table through list_month_ends (sorted and paged by the database). Profit is a cost column (COST READ RULE): this service never reads it.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Currency } from "../bills.ts";
import { errorCode, withTimeout } from "../errors.ts";
import type { ReportsDb } from "../reports.ts";
import { toDbError } from "./errors.ts";
import { allPages, PAGE } from "./pages.ts";
import { caller } from "./rpc.ts";

type CurrencyRow = { id: number; code: string; symbol: string; is_base: boolean };
const currency = (c: CurrencyRow): Currency => ({ id: c.id, code: c.code, symbol: c.symbol, isBase: c.is_base });

export function supabaseReports(client: SupabaseClient, onLoginGone: (code: string) => void): ReportsDb {
  const { call, rows } = caller(client, onLoginGone);
  const currencies = async () => {
    const list = (await allPages((from) => rows<CurrencyRow[]>(client.from("currency").select("id, code, symbol, is_base").order("id").range(from, from + PAGE - 1)))).map(currency);
    const base = list.find((c) => c.isBase) ?? list[0];
    return { list, base, of: (id: number) => list.find((c) => c.id === id) ?? base };
  };
  return {
    async load(from) {
      const [{ base, of }, sales, summary, owed, owing] = await Promise.all([
        currencies(),
        // counted in the database (report_period_sales): the bills stay there. An empty bill is not a sale; a bill counts when it is paid;
        // a later refund counts on its own day (REFUND DAY RULE).
        call<{ bills: number | string; total: number | string; discounts: number | string }>("report_period_sales", { p_from: from.toISOString() }),
        allPages((from) => rows<{ id_currency: number; balance: number | string; tips: number | string; debt: number | string; customer_debt: number | string }[]>(
          client.from("business_summary").select("id_currency, balance, tips, debt, customer_debt").order("id_currency").range(from, from + PAGE - 1))),
        // how many suppliers are owed: their summaries with something due (a supplier has one per currency). Only NO_PERMISSION degrades to null.
        allPages((from) => rows<{ id_supplier: number }[]>(client.from("business_supplier_summary").select("id_supplier").gt("total_due", 0)
          .order("id_supplier").order("id_currency").range(from, from + PAGE - 1)))
          .catch((e) => { if (errorCode(e) === "NO_PERMISSION") return null; throw e; }),
        // how many customers owe: counted by the database, timed and checked like every other read. shortcut: a login whose read
        // policy hides the customer list (view_reports without take_payment, manage_customers or corrections) counts 0.
        withTimeout(Promise.resolve(client.from("business_customer").select("id", { count: "exact", head: true }).eq("is_deleted", false).gt("debt", 0)))
          .then((r) => {
            if (r.error) {
              const err = toDbError(r.error);
              if (err.code === "LOGIN_AGAIN" || err.code === "STAFF_INACTIVE") onLoginGone(err.code);
              if (err.code === "NO_PERMISSION") return null;
              throw err;
            }
            return r.count ?? 0;
          }),
      ]);
      return {
        base,
        sales: { bills: Number(sales.bills), total: Number(sales.total), discounts: Number(sales.discounts) },
        totals: summary.map((t) => ({ currency: of(t.id_currency), balance: Number(t.balance), tips: Number(t.tips), debt: Number(t.debt),
          customerDebt: Number(t.customer_debt) })).sort((a, b) => Number(b.currency.isBase) - Number(a.currency.isBase)),
        suppliersOwed: owed === null ? null : new Set(owed.map((x) => x.id_supplier)).size, customersOwing: owing,
      };
    },
    async owed() {
      const [{ base }, r] = await Promise.all([currencies(), call<{ suppliers: { due: number | string; overdue_due: number | string; overdue: number } | null;
        customers: { owed: number | string; customers: number; bills: number } | null }>("read_owed", {})]);
      return { base, suppliers: r.suppliers && { due: Number(r.suppliers.due), overdueDue: Number(r.suppliers.overdue_due), overdue: r.suppliers.overdue },
        customers: r.customers && { owed: Number(r.customers.owed), customers: r.customers.customers, bills: r.customers.bills } };
    },
    async months(q) {
      const [{ of }, r] = await Promise.all([currencies(), call<{ rows: { period_month: string; id_currency: number; balance: number | string;
        debt: number | string; tips: number | string; customer_debt: number | string }[]; total: number }>("list_month_ends",
        { p_sort: q.sort, p_descending: q.descending, p_offset: q.offset })]);
      return { total: r.total, rows: r.rows.map((m) => ({ month: m.period_month, currency: of(m.id_currency), balance: Number(m.balance), debt: Number(m.debt),
        customerDebt: Number(m.customer_debt), tips: Number(m.tips) })) };
    },
  };
}
