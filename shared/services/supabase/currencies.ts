// shared/services/supabase/currencies.ts — the business's currencies, read once for a service (suppliers, bills, inventory,
// expenses, customers). Every row shows in the currency it was saved in, also one the owner turned off later (all); only the
// ones still on are offered for new money (on), since the database refuses the others (CURRENCY_INACTIVE).
// Why: reading only the ones still on showed a $1,000 supplier payment as 1,000 IQD once USD was turned off.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Currency } from "../bills.ts";
import { allPages, PAGE } from "./pages.ts";

type Row = { id: number; code: string; symbol: string; is_base: boolean; is_active: boolean };

export async function readCurrencies(client: SupabaseClient, rows: <R>(q: PromiseLike<{ data: unknown; error: unknown }>) => Promise<R>):
  Promise<{ all: Currency[]; on: Currency[] }> {
  const list = await allPages((from) => rows<Row[]>(client.from("currency").select("id, code, symbol, is_base, is_active")
    .order("id").range(from, from + PAGE - 1)));
  const all = list.map((c) => ({ id: c.id, code: c.code, symbol: c.symbol, isBase: c.is_base }));
  return { all, on: all.filter((_, i) => list[i].is_active) };
}
