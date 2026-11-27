// shared/services/supabase/menu.ts — the Menu page's service on the cloud: reads the sections, products, prices and
// kitchen costs (their staff read policies limit every row to the login's business, sql/migrations/0013), and changes
// them only through the database functions (RPC ONLY RULE). The business always comes from the login, never from here.
import type { SupabaseClient } from "@supabase/supabase-js";
import { fullName, type MenuDb, type Unit } from "../menu.ts";
import type { LocalText } from "../text.ts";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";

type ProductRow = {
  id: number; id_menu: number; name: LocalText; unit: Unit; is_prepared: boolean; is_active: boolean; item_left: number | string;
  product_price: { price: number | string } | { price: number | string }[] | null;
  product_prep: { cost: number | string } | { cost: number | string }[] | null;
};

/** A one-to-one embed comes back as an object or a one-row list, depending on how the relation is read. */
const one = <T,>(v: T | T[] | null): T | null => (Array.isArray(v) ? v[0] ?? null : v);

export function supabaseMenu(client: SupabaseClient, onLoginGone: (code: string) => void): MenuDb {
  // a login that is no longer valid (expired, password changed: STAFF TOKEN RULE) signs this device out
  const fail = (e: unknown) => {
    const err = e instanceof DbError ? e : toDbError(e as never);
    if (err.code === "LOGIN_AGAIN" || err.code === "STAFF_INACTIVE") onLoginGone(err.code);
    return err;
  };
  const call = async (fn: string, args: Record<string, unknown>) => {
    const { data, error } = await withTimeout(Promise.resolve(client.rpc(fn, args)));
    if (error) throw fail(error);
    return data as { id: number };
  };

  return {
    async load() {
      const [sections, products, currency] = await withTimeout(Promise.all([
        client.from("menu").select("id, name").eq("is_deleted", false).order("id"),
        client.from("product").select("id, id_menu, name, unit, is_prepared, is_active, item_left," +
          " product_price!product_price_product_fkey(price), product_prep!product_prep_product_fkey(cost)")
          .eq("is_deleted", false).order("id"),
        client.from("currency").select("code, decimal_places").eq("is_base", true).maybeSingle(),
      ]));
      for (const r of [sections, products, currency]) if (r.error) throw fail(r.error);
      return {
        currency: { code: currency.data?.code ?? "IQD", decimals: currency.data?.decimal_places ?? 0 },
        sections: (sections.data ?? []).map((s) => ({ id: s.id, name: s.name as LocalText })),
        products: (products.data as unknown as ProductRow[]).map((p) => {
          const price = one(p.product_price)?.price;
          const cost = one(p.product_prep)?.cost;
          const stock = Number(p.item_left);
          return { id: p.id, idMenu: p.id_menu, name: p.name, unit: p.unit, isPrepared: p.is_prepared, isActive: p.is_active,
            price: price == null ? null : Number(price), cost: cost == null ? null : Number(cost), stock,
            // shortcut: a sale also locks them (fn_product_lock_fields), which this page cannot read; the save then
            // answers PRODUCT_LOCKED with its own message. Read sales here if owners trip over it.
            locked: stock > 0 || cost != null };
        }),
      };
    },
    async addSection(requestKey, name) { return (await call("create_menu", { p_request_key: requestKey, p_name: fullName(name) })).id; },
    async renameSection(id, name) { await call("update_menu", { p_id_menu: id, p_name: fullName(name), p_is_deleted: false }); },
    async removeSection(s) { await call("update_menu", { p_id_menu: s.id, p_name: fullName(s.name), p_is_deleted: true }); },
    async addProduct(requestKey, p) {
      return (await call("create_product", { p_request_key: requestKey, p_id_menu: p.idMenu, p_name: fullName(p.name),
        p_unit: p.unit, p_is_prepared: p.isPrepared })).id;
    },
    async updateProduct(id, p) {
      await call("update_product", { p_id_product: id, p_id_menu: p.idMenu, p_name: fullName(p.name), p_unit: p.unit,
        p_is_prepared: p.isPrepared, p_is_active: p.isActive, p_is_deleted: false });
    },
    async removeProduct(p) {
      await call("update_product", { p_id_product: p.id, p_id_menu: p.idMenu, p_name: fullName(p.name), p_unit: p.unit,
        p_is_prepared: p.isPrepared, p_is_active: p.isActive, p_is_deleted: true });
    },
    async setPrice(id, price) { await call("set_product_price", { p_id_product: id, p_price: price }); },
    async setCost(id, cost) { await call("set_product_prep_cost", { p_id_product: id, p_cost: cost }); },
  };
}
