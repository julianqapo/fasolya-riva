// shared/services/supabase/settings.ts — the Settings service on the cloud: reads the currencies and their rates (their
// read policies limit them to the login's business) and changes them only through the database functions.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { SettingsDb } from "../settings.ts";
import { caller } from "./rpc.ts";

export function supabaseSettings(client: SupabaseClient, onLoginGone: (code: string) => void): SettingsDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async currencies() {
      const [cur, rates] = await Promise.all([
        rows<{ id: number; code: string; symbol: string; decimal_places: number; is_base: boolean; is_active: boolean }[]>(client.from("currency")
          .select("id, code, symbol, decimal_places, is_base, is_active").order("id")),
        rows<{ id_currency_from: number; rate: number | string }[]>(client.from("exchange_rate").select("id_currency_from, rate")),
      ]);
      return cur.map((c) => ({ id: c.id, code: c.code, symbol: c.symbol, decimals: c.decimal_places, isBase: c.is_base, isActive: c.is_active,
        rate: c.is_base ? null : ((r) => (r ? Number(r.rate) : null))(rates.find((r) => r.id_currency_from === c.id)) }));
    },
    async addCurrency(code, symbol, decimals) {
      await call("add_currency", { p_code: code.trim().toUpperCase(), p_symbol: symbol.trim(), p_decimal_places: decimals });
    },
    async updateCurrency(c, n) {
      await call("update_currency", { p_id_currency: c.id, p_code: n.code.trim().toUpperCase(), p_symbol: n.symbol.trim(),
        p_decimal_places: n.decimals, p_is_active: n.isActive });
    },
    async deleteCurrency(c) { await call("delete_currency", { p_id_currency: c.id }); },
    async setRate(idCurrency, rate, direction) { await call("set_exchange_rate", { p_id_currency: idCurrency, p_rate: rate, p_direction: direction }); },
    async closeBusiness() { await call("close_business", {}); },
  };
}
