// shared/services/supabase/settings.ts — the Settings service on the cloud: reads the currencies and their rates (their
// read policies limit them to the login's business; the table through list_currencies, sorted and paged by the database) and changes them only through the database functions.
// The business's own payment account (ONLINE PAYMENT GATEWAY RULE) is read with get_payment_gateways and saved or checked only
// through the payment-gateway cloud function, which alone touches the secret.
import type { SupabaseClient } from "@supabase/supabase-js";
import { testPaymentsAllowed, type City, type PaymentGateway, type SettingsDb } from "../settings.ts";
import { DbError, withTimeout } from "../errors.ts";
import { caller } from "./rpc.ts";
import { allPages, PAGE } from "./pages.ts";

type CityRow = { id: number; name_en: string; name_ar: string | null; name_syr: string | null; name_ku: string | null; province_en: string | null };
const city = (c: CityRow): City => ({ id: c.id, name: { en: c.name_en, ar: c.name_ar, syr: c.name_syr, ku: c.name_ku }, province: c.province_en });
const CITY = "id, name_en, name_ar, name_syr, name_ku, province_en";

type GatewayRow = { provider: PaymentGateway["provider"]; settings: Record<string, string>; secret_last4: string; is_test_mode: boolean; is_enabled: boolean;
  tested_at: string | null; test_passed: boolean };
const gateway = (g: GatewayRow): PaymentGateway => ({ provider: g.provider, settings: g.settings ?? {}, secretLast4: g.secret_last4,
  testMode: g.is_test_mode, enabled: g.is_enabled, checkedAt: g.tested_at ? new Date(g.tested_at) : null, checkPassed: g.test_passed });

/** `functions`: the cloud functions' address, the project's public key and the login this device holds, for the
 *  payment-gateway cloud function; none on the shop PC's address (the payment account lives only on the cloud). */
export function supabaseSettings(client: SupabaseClient, onLoginGone: (code: string) => void,
  functions?: { url: string; key: string; token: () => Promise<string | null> }): SettingsDb {
  const { call, rows } = caller(client, onLoginGone);
  // the payment-gateway cloud function: it asks the provider (up to 10 seconds) before it answers, so 25 seconds in all
  const payments = async <R>(body: Record<string, unknown>): Promise<R> => {
    if (!functions) throw new DbError("CLOUD_ONLY");
    const token = await functions.token();
    if (!token) throw new DbError("LOGIN_AGAIN");
    let res: Response;
    try {
      res = await withTimeout(fetch(`${functions.url}/payment-gateway`, { method: "POST",
        headers: { "Content-Type": "application/json", apikey: functions.key, Authorization: `Bearer ${token}` }, body: JSON.stringify(body) }), 25_000);
    } catch (e) { throw e instanceof DbError ? e : new DbError("OFFLINE"); }
    const answer = await res.json().catch(() => null) as ({ code?: string } & R) | null;
    if (!res.ok) {
      const code = typeof answer?.code === "string" ? answer.code : res.status >= 500 ? "PAYMENTS_UNAVAILABLE" : "UNKNOWN";
      if (code === "LOGIN_AGAIN" || code === "STAFF_INACTIVE") onLoginGone(code);
      throw new DbError(code);
    }
    return answer as R;
  };
  const notes = async () =>
    (await allPages((from) => rows<{ id: number; shortcut: string }[]>(client.from("shortcut_order").select("id, shortcut").order("shortcut").order("id").range(from, from + PAGE - 1)))).map((n) => ({ id: n.id, text: n.shortcut }));
  return {
    async currencies() {
      const [cur, rates] = await Promise.all([
        allPages((from) => rows<{ id: number; code: string; symbol: string; is_base: boolean; is_active: boolean }[]>(client.from("currency")
          .select("id, code, symbol, is_base, is_active").order("id").range(from, from + PAGE - 1))),
        allPages((from) => rows<{ id_currency_from: number; id_currency_to: number; rate: number | string }[]>(client.from("exchange_rate")
          .select("id_currency_from, id_currency_to, rate")
          .order("id_currency_from").order("id_currency_to").range(from, from + PAGE - 1))),
      ]);
      const base = cur.find((c) => c.is_base);
      return cur.map((c) => ({ id: c.id, code: c.code, symbol: c.symbol, isBase: c.is_base, isActive: c.is_active,
        rate: c.is_base ? null : ((r) => (r ? Number(r.rate) : null))(rates.find((r) => r.id_currency_from === c.id && r.id_currency_to === base?.id)) }));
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
      const [loc, owner, saved, listing, payments_, email] = await Promise.all([
        rows<{ id_city: number; street: string; unit_number: string | null; directions: string | null; latitude: number | null;
          city: CityRow | CityRow[] | null } | null>(client.from("business_location")
          .select(`id_city, street, unit_number, directions, latitude, city:city!business_location_city_fkey(${CITY})`).maybeSingle()).catch(() => null),
        rows<{ username: string | null }[]>(client.from("staff").select("username").eq("is_admin", true).limit(1)),
        notes(),
        // cloud only: no row = never chosen = listed (0294); the shop PC of a hybrid business has no such table (null)
        rows<{ is_listed: boolean } | null>(client.from("business_search_listing").select("is_listed").maybeSingle())
          .then((r) => r?.is_listed ?? true, () => null),
        // cloud only and the owner's only (get_payment_gateways): anywhere else it is not shown (null)
        functions ? call<GatewayRow[]>("get_payment_gateways", {}).then((g) => g.map(gateway), () => null) : Promise.resolve(null),
        // the owner's login email: this login's own business row (business_staff_read); the page shows it to the owner only
        rows<{ email: string } | null>(client.from("business").select("email").maybeSingle()).then((b) => b?.email ?? null, () => null),
      ]);
      const c = loc ? (Array.isArray(loc.city) ? loc.city[0] : loc.city) : null;
      return { location: loc && c ? { city: city(c), street: loc.street, unit: loc.unit_number, directions: loc.directions, point: loc.latitude !== null } : null,
        posUsername: owner[0]?.username || null, notes: saved, inSearch: listing, payments: payments_,
        testPayments: !!functions && testPaymentsAllowed(functions.url), ownerEmail: email };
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
    async savePaymentGateway(g) {
      const settings = Object.fromEntries(Object.entries(g.settings).map(([k, v]) => [k, v.trim()]));
      await payments({ action: "save", provider: g.provider, testMode: g.testMode, settings, secret: g.secret?.trim() || null });
    },
    async testPaymentGateway(provider) {
      const r = await payments<{ test_passed: boolean }>({ action: "test", provider });
      return { passed: r.test_passed === true };
    },
    async setPaymentGatewayEnabled(provider, on) { await call("set_payment_gateway_enabled", { p_provider: provider, p_is_enabled: on }); },
    async setPosLogin(username, password) { await call("set_owner_pos_login", { p_username: username.trim().toLowerCase(), p_password: password }); },
    async resetPosPassword(password) { await call("request_owner_pos_password", { p_password: password }); },
    async addNote(text) { await call("add_shortcut_order", { p_shortcut: text.trim() }); },
    async removeNote(id) { await call("remove_shortcut_order", { p_id_shortcut_order: id }); },
    async closeBusiness() { await call("close_business", {}); },
  };
}
