// shared/services/supabase/insights.ts — the Insights service on the cloud (and on the shop PC, which answers the same
// paths): each tab is one database function that counts, sorts and pages (insight_forecast, insight_waste, insight_profit,
// insight_busy_hours, insight_suppliers, insight_shopping_list; 0355, 0356). The functions check the login (the owner or advanced_reports) and read
// only its business; this file only turns their numbers (sent as text for exact decimals) into numbers.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Unit } from "../menu.ts";
import type { LocalText } from "../text.ts";
import type { Confidence, InsightsDb, PageQuery, SupplierPrice } from "../insights.ts";
import { caller } from "./rpc.ts";

type N = number | string;
const num = (x: N) => Number(x);
const opt = (x: N | null | undefined) => (x === null || x === undefined ? null : Number(x));
const page = (q: PageQuery<string>) => ({ p_sort: q.sort, p_descending: q.descending, p_language: q.language, p_offset: q.offset });
type Base = { id: number; name: LocalText; unit: Unit };
type Price = { id_supplier: number; supplier: string; price: N; at: string };
const price = (p: Price | null): SupplierPrice | null => (p ? { idSupplier: p.id_supplier, supplier: p.supplier, price: num(p.price), at: p.at } : null);

export function supabaseInsights(client: SupabaseClient, onLoginGone: (code: string) => void): InsightsDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async baseCurrency() {
      const r = await rows<{ code: string }[]>(client.from("currency").select("code").eq("is_base", true).limit(1));
      return r[0]!.code;   // every business has its base currency from sign-up (BUSINESS REGISTRATION RULE)
    },
    async forecast(q) {
      const r = await call<{ rows: (Base & { left: N; daily: N | null; week: N | null; month: N | null; buy_week: N | null; buy_month: N | null;
        days_left: number | null; expiring: N | null; next_expiry: string | null; confidence: Confidence })[]; total: number; today: string;
        occasions: { name: string; starts: string; ends: string }[]; counts: Record<Confidence, number> }>("insight_forecast", page(q));
      return { total: r.total, today: r.today, occasions: r.occasions, counts: r.counts, rows: r.rows.map((x) => ({ id: x.id, name: x.name, unit: x.unit,
        left: num(x.left), daily: opt(x.daily), week: opt(x.week), month: opt(x.month), buyWeek: opt(x.buy_week), buyMonth: opt(x.buy_month),
        daysLeft: x.days_left, expiring: opt(x.expiring), nextExpiry: x.next_expiry, confidence: x.confidence })) };
    },
    async waste(from, q) {
      const r = await call<{ rows: (Base & { damaged: N; expired: N; quantity: N; cost: N })[]; total: number; cost: N; damaged_cost: N; expired_cost: N }>(
        "insight_waste", { p_from: from.toISOString(), ...page(q) });
      return { total: r.total, cost: num(r.cost), damagedCost: num(r.damaged_cost), expiredCost: num(r.expired_cost),
        rows: r.rows.map((x) => ({ id: x.id, name: x.name, unit: x.unit, damaged: num(x.damaged), expired: num(x.expired), quantity: num(x.quantity), cost: num(x.cost) })) };
    },
    async profit(from, q) {
      const r = await call<{ rows: (Base & { quantity: N; sales: N; cost: N; profit: N; margin: N | null })[]; total: number; sales: N; cost: N; profit: N }>(
        "insight_profit", { p_from: from.toISOString(), ...page(q) });
      return { total: r.total, sales: num(r.sales), cost: num(r.cost), profit: num(r.profit),
        rows: r.rows.map((x) => ({ id: x.id, name: x.name, unit: x.unit, quantity: num(x.quantity), sales: num(x.sales), cost: num(x.cost),
          profit: num(x.profit), margin: opt(x.margin) })) };
    },
    async busyHours(from) {
      const r = await call<{ cells: { weekday: number; hour: number; bills: N; sales: N }[]; weekdays: Record<string, number>; bills: N; sales: N }>(
        "insight_busy_hours", { p_from: from.toISOString() });
      return { bills: num(r.bills), sales: num(r.sales), weekdays: Object.fromEntries(Object.entries(r.weekdays).map(([k, v]) => [Number(k), Number(v)])),
        cells: r.cells.map((c) => ({ weekday: c.weekday, hour: c.hour, bills: num(c.bills), sales: num(c.sales) })) };
    },
    async shoppingList(days) {
      const r = await call<{ days: 7 | 30; total: N; suppliers: { id_supplier: number; supplier: string; total: N; lines: (Base & { quantity: N; price: N; total: N })[] }[];
        unassigned: (Base & { quantity: N })[] }>("insight_shopping_list", { p_days: days });
      return { days: r.days, total: num(r.total),
        suppliers: r.suppliers.map((x) => ({ idSupplier: x.id_supplier, supplier: x.supplier, total: num(x.total),
          lines: x.lines.map((l) => ({ id: l.id, name: l.name, unit: l.unit, quantity: num(l.quantity), price: num(l.price), total: num(l.total) })) })),
        unassigned: r.unassigned.map((u) => ({ id: u.id, name: u.name, unit: u.unit, quantity: num(u.quantity) })) };
    },
    async suppliers(filter, q) {
      const r = await call<{ rows: (Base & { last: Price | null; cheapest: Price | null; saving: N; saving_month: N;
        rise: (Price & { before: N; percent: N }) | null; offers: (Price & { in_use: boolean })[] | null })[]; total: number;
        counts: Record<"all" | "cheaper" | "raised", number>; saving_month: N }>("insight_suppliers", { p_filter: filter, ...page(q) });
      return { total: r.total, counts: r.counts, savingMonth: num(r.saving_month), rows: r.rows.map((x) => ({ id: x.id, name: x.name, unit: x.unit,
        last: price(x.last), cheapest: price(x.cheapest), saving: num(x.saving), savingMonth: num(x.saving_month),
        rise: x.rise ? { ...price(x.rise)!, before: num(x.rise.before), percent: num(x.rise.percent) } : null,
        offers: (x.offers ?? []).map((o) => ({ ...price(o)!, inUse: o.in_use })) })) };
    },
  };
}
