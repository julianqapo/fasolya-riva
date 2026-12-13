// shared/services/supabase/settings.ts — the Settings service on the cloud: reads the currencies and their rates (their
// read policies limit them to the login's business; the table through list_currencies, sorted and paged by the database) and changes them only through the database functions.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { City, SettingsDb } from "../settings.ts";
import { caller } from "./rpc.ts";
import { allPages, PAGE } from "./pages.ts";

type CityRow = { id: number; name_en: string; name_ar: string | null; name_syr: string | null; name_ku: string | null; province_en: string | null };
const city = (c: CityRow): City => ({ id: c.id, name: { en: c.name_en, ar: c.name_ar, syr: c.name_syr, ku: c.name_ku }, province: c.province_en });
const CITY = "id, name_en, name_ar, name_syr, name_ku, province_en";

export function supabaseSettings(client: SupabaseClient, onLoginGone: (code: string) => void): SettingsDb {
  const { call, rows } = caller(client, onLoginGone);
  const notes = async () =>
    (await allPages((from) => rows<{ id: number; shortcut: string }[]>(client.from("shortcut_order").select("id, shortcut").order("shortcut").order("id").range(from, from + PAGE - 1)))).map((n) => ({ id: n.id, text: n.shortcut }));
  return {
    async currencies() {
      const [cur, rates] = await Promise.all([
        allPages((from) => rows<{ id: number; code: string; symbol: string; is_base: boolean; is_active: boolean }[]>(client.from("currency")
          .select("id, code, symbol, is_base, is_active").order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id_currency_from: number; rate: number | string }[]>(client.from("exchange_rate").select("id_currency_from, rate")
          .order("id_currency_from").order("id_currency_to").range(from, from + PAGE - 1))),
      ]);
      return cur.map((c) => ({ id: c.id, code: c.code, symbol: c.symbol, isBase: c.is_base, isActive: c.is_active,
        rate: c.is_base ? null : ((r) => (r ? Number(r.rate) : null))(rates.find((r) => r.id_currency_from === c.id)) }));
    },
    async page(q) {
      const r = await call<{ rows: { id: number; code: string; symbol: string; is_base: boolean; is_active: boolean;
        rate: number | string | null }[]; total: number }>("list_currencies", { p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, rows: r.rows.map((c) => ({ id: c.id, code: c.code, symbol: c.symbol, isBase: c.is_base,
        isActive: c.is_active, rate: c.rate === null ? null : Number(c.rate) })) };
    },
    async addCurrency(code, symbol) {
      await call("add_currency", { p_code: code.trim().toUpperCase(), p_symbol: symbol.trim() });
    },
    async updateCurrency(c, n) {
      await call("update_currency", { p_id_currency: c.id, p_code: n.code.trim().toUpperCase(), p_symbol: n.symbol.trim(),
        p_is_active: n.isActive });
    },
    async deleteCurrency(c) { await call("delete_currency", { p_id_currency: c.id }); },
    async setRate(idCurrency, rate, direction) { await call("set_exchange_rate", { p_id_currency: idCurrency, p_rate: rate, p_direction: direction }); },
    async business() {
      const [loc, owner, saved, listing] = await Promise.all([
        rows<{ id_city: number; street: string; unit_number: string | null; directions: string | null; latitude: number | null;
          city: CityRow | CityRow[] | null } | null>(client.from("business_location")
          .select(`id_city, street, unit_number, directions, latitude, city:city!business_location_city_fkey(${CITY})`).maybeSingle()).catch(() => null),
        rows<{ username: string | null }[]>(client.from("staff").select("username").eq("is_admin", true).limit(1)),
        notes(),
        // cloud only: no row = never chosen = listed (0294); the shop PC of a hybrid business has no such table (null)
        rows<{ is_listed: boolean } | null>(client.from("business_search_listing").select("is_listed").maybeSingle())
          .then((r) => r?.is_listed ?? true, () => null),
      ]);
      const c = loc ? (Array.isArray(loc.city) ? loc.city[0] : loc.city) : null;
      return { location: loc && c ? { city: city(c), street: loc.street, unit: loc.unit_number, directions: loc.directions, point: loc.latitude !== null } : null,
        posUsername: owner[0]?.username || null, notes: saved, inSearch: listing };
    },
    notes,
    async cities(text) {
      const q = text.trim().replace(/[%_,()]/g, " ").trim();
      if (!q) return [];
      const like = `%${q}%`;
      return (await rows<CityRow[]>(client.from("city").select(CITY)
        .or(`name_en.ilike.${like},name_ar.ilike.${like},name_ku.ilike.${like},name_syr.ilike.${like}`).order("population", { ascending: false }).limit(20))).map(city);
    },
    async setLocation(l) {
      await call("set_business_location", { p_id_city: l.idCity, p_street: l.street.trim(), p_unit_number: l.unit.trim() || null,
        p_directions: l.directions.trim() || null, p_latitude: l.latitude, p_longitude: l.longitude });
    },
    async setSearchListing(on) { await call("set_search_listing", { p_is_listed: on }); },
    async setPosLogin(username, password) { await call("set_owner_pos_login", { p_username: username.trim().toLowerCase(), p_password: password }); },
    async resetPosPassword(password) { await call("request_owner_pos_password", { p_password: password }); },
    async addNote(text) { await call("add_shortcut_order", { p_shortcut: text.trim() }); },
    async removeNote(id) { await call("remove_shortcut_order", { p_id_shortcut_order: id }); },
    async closeBusiness() { await call("close_business", {}); },
  };
}
