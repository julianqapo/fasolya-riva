// shared/services/supabase/customer.ts — the customer app's services on the cloud (Supabase). Reads go straight to the
// database as the customer's own login (its RLS and functions decide what they see); every write goes through the
// customer cloud API (cloud/functions/customer-api), which runs it as the same login and logs a failure for the
// developer (WHO LOGS A FAILED ACTION). Both give up after 10 seconds (TIMEOUT) and answer with the database's own code.
import { createClient, type SupabaseClient, type Session } from "@supabase/supabase-js";
import type { CustomerAuth, CustomerServices, CustomerSession, Place, PlacesService, Profile, ProfileService } from "../customer.ts";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";
import { sendEmailCode, verifyEmailCode } from "./email-code.ts";

/** Runs one customer write through the cloud API, as the signed-in customer. */
export type Api = <R = Record<string, unknown>>(fn: string, args?: Record<string, unknown>) => Promise<R>;

export function customerApi(client: SupabaseClient, functionsUrl: string, publishableKey: string): Api {
  return async (fn, args = {}) => {
    const token = (await client.auth.getSession()).data.session?.access_token;
    if (!token) throw new DbError("LOGIN_AGAIN");
    let res: Response;
    try {
      res = await withTimeout(fetch(`${functionsUrl}/customer-api`, { method: "POST",
        headers: { "Content-Type": "application/json", apikey: publishableKey, Authorization: `Bearer ${token}` },
        body: JSON.stringify({ fn, args }) }));
    } catch (e) { throw e instanceof DbError ? e : new DbError("OFFLINE"); }
    const body = await res.json().catch(() => null);
    if (!res.ok) throw res.status >= 500 && !body ? new DbError("UNKNOWN", `customer-api ${res.status}`) : toDbError(body);
    return body as never;
  };
}

/** The customer's account as the database gives it (get_my_profile), or null before the name step. */
export function profileFrom(row: Record<string, unknown> | null): Profile | null {
  if (!row || !row.id) return null;
  const mode = row.color_mode === "light" || row.color_mode === "dark" ? row.color_mode : "system";
  return { id: String(row.id), name: String(row.name ?? ""), email: String(row.email ?? ""),
    nickname: (row.nickname as string | null) ?? null, themeId: (row.theme_id as string | null) ?? null, colorMode: mode };
}

export function supabaseCustomerServices(url: string, publishableKey: string): CustomerServices {
  const client = createClient(url, publishableKey, { auth: { persistSession: true, autoRefreshToken: true } });
  const api = customerApi(client, `${url}/functions/v1`, publishableKey);
  const listeners = new Set<(s: CustomerSession | null) => void>();
  const tell = (s: CustomerSession | null) => listeners.forEach((l) => l(s));

  const read = async (session: Session | null): Promise<CustomerSession | null> => {
    if (!session) return null;
    const { data, error } = await withTimeout(Promise.resolve(client.rpc("get_my_profile")));
    if (error) throw toDbError(error);
    return { email: session.user.email ?? "", profile: profileFrom(data as Record<string, unknown> | null) };
  };

  const auth: CustomerAuth = {
    async current() { return read((await client.auth.getSession()).data.session); },
    async sendCode(email) {
      await sendEmailCode(client, email, typeof window === "undefined" ? undefined : `${window.location.origin}/login`);
    },
    async verifyCode(email, code) {
      const s = await read(await verifyEmailCode(client, email, code));
      if (!s) throw new DbError("WRONG_CODE");
      tell(s);
      return s;
    },
    async register(name, nickname) {
      await api("register_customer", { p_name: name.trim(), p_nickname: nickname.trim() || null });
      const s = await auth.current();
      if (!s?.profile) throw new DbError("UNKNOWN", "register_customer returned no account");
      tell(s);
      return s.profile;
    },
    async signOut() { await client.auth.signOut(); tell(null); },
    onChange(listener) {
      listeners.add(listener);
      const { data } = client.auth.onAuthStateChange((event) => { if (event === "SIGNED_OUT") listener(null); });
      return () => { listeners.delete(listener); data.subscription.unsubscribe(); };
    },
  };

  const profile: ProfileService = {
    async update(p) {
      await api("update_my_profile", { p_name: p.name, p_nickname: p.nickname, p_theme_id: p.themeId, p_color_mode: p.colorMode });
    },
  };

  const call = async <R,>(fn: string, args: Record<string, unknown> = {}): Promise<R> => {
    const { data, error } = await withTimeout(Promise.resolve(client.rpc(fn, args)));
    if (error) throw toDbError(error);
    return data as R;
  };

  const places: PlacesService = {
    async search(q) {
      const r = await call<{ results: Record<string, unknown>[]; has_more: boolean }>("search_businesses", {
        p_text: q.text.trim() || null, p_type: q.type || null, p_id_city: null,
        p_latitude: q.near?.latitude ?? null, p_longitude: q.near?.longitude ?? null, p_offset: q.offset });
      return { results: (r?.results ?? []).map(placeFrom), hasMore: !!r?.has_more };
    },
    async pin(idBusiness, on) { await api(on ? "add_favourite_business" : "remove_favourite_business", { p_id_business: idBusiness }); },
  };

  return { auth, profile, places };
}

/** A place as search_businesses gives it. */
export function placeFrom(r: Record<string, unknown>): Place {
  const city = (r.location as { city?: Record<string, string> } | null)?.city;
  return { id: Number(r.id), slug: String(r.slug), name: String(r.name), type: String(r.type), takesOrders: !!r.takes_orders,
    pinned: !!r.is_favourite, distanceKm: r.distance_km == null ? null : Number(r.distance_km),
    city: city ? { en: city.name_en, ar: city.name_ar, syr: city.name_syr, ku: city.name_ku } : null };
}
