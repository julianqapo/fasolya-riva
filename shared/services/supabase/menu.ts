// shared/services/supabase/menu.ts — the Menu page's service on the cloud: reads the sections, products, prices and
// kitchen costs (their staff read policies limit every row to the login's business, sql/migrations/0013), and changes
// them only through the database functions (RPC ONLY RULE). The business always comes from the login, never from here.
import { businessZone, dateField } from "../zone.ts";
import type { SupabaseClient } from "@supabase/supabase-js";
import { fullName, type MenuDb, type SaleReason, type Unit } from "../menu.ts";
import type { LocalText } from "../text.ts";
import { DbError, errorCode, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";
import { allPages, PAGE } from "./pages.ts";

type ProductRow = {
  id: number; id_menu: number; name: LocalText; description: LocalText | null; unit: Unit; is_prepared: boolean; is_active: boolean; item_left: number | string;
  product_price: { price: number | string } | { price: number | string }[] | null;
  product_prep: { cost: number | string } | { cost: number | string }[] | null;
};
type PhotoRow = { cloud_path: string; is_uploaded: boolean; local_path: string | null };

/** A one-to-one embed comes back as an object or a one-row list, depending on how the relation is read. */
const one = <T,>(v: T | T[] | null): T | null => (Array.isArray(v) ? v[0] ?? null : v);

/** onShopPc: the client talks to a shop PC (its own address), which holds the photos still waiting to go to the cloud. */
export function supabaseMenu(client: SupabaseClient, onLoginGone: (code: string) => void, onShopPc = false): MenuDb {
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
  // IMAGE SYNC RULE: a photo shows where its file is: in the cloud once uploaded; on a hybrid shop PC also while it waits
  // to go (local_path; the PC serves its own copy, and sends a tablet to the cloud for one it has not fetched yet).
  // Neither (local_path NULL, never uploaded): lost.
  const lost = (r: PhotoRow) => !r.is_uploaded && !r.local_path;
  // on the cloud a photo still waiting on its shop PC has no file yet: left out until it is uploaded
  const here = (r: PhotoRow) => r.is_uploaded || (onShopPc && !!r.local_path);
  // its public address, which never ends (0224); shortcut: the plain file (already at most 1280px, PHOTO PATH RULE); use
  // Storage's resizing (transform) once the project's plan has it and the menu shows many photos at once
  const url = (path: string) => client.storage.from("products").getPublicUrl(path).data.publicUrl;

  return {
    async load() {
      const read = async <T,>(q: PromiseLike<{ data: T[] | null; error: { message: string } | null }>) => {
        const r = await withTimeout(Promise.resolve(q));
        if (r.error) throw fail(r.error);
        return r.data ?? [];
      };
      let expiredError: string | undefined;   // the expired batches' read failed: its code, so the Bill can say so
      const [sections, products, currency, onSale, mains, old] = await Promise.all([
        allPages((from) => read(client.from("menu").select("id, name").eq("is_deleted", false).order("id").range(from, from + PAGE - 1))),
        allPages((from) => read(client.from("product").select("id, id_menu, name, description, unit, is_prepared, is_active, item_left," +
          " product_price!product_price_product_fkey(price), product_prep!product_prep_product_fkey(cost)")
          .eq("is_deleted", false).order("id").range(from, from + PAGE - 1))),
        withTimeout(Promise.resolve(client.from("currency").select("code").eq("is_base", true).maybeSingle())),
        // what can be sold now, from the database: a waiter may not read kitchen costs (list_products_on_sale)
        withTimeout(Promise.resolve(client.rpc("list_products_on_sale"))),
        // each product's main photo (one at most: uq_product_img_main), for the Bill's dish squares; its own list, since
        // the shop PC answers at most 2 joined lists and no filter inside one
        allPages((from) => read(client.from("product_img").select("id_product, cloud_path, is_uploaded, local_path")
          .eq("is_main", true).order("id").range(from, from + PAGE - 1))),
        // the batches past their expiry date that still hold some, for the Bill's warning; unreadable, the menu still opens and
        // says why (expiredError), never "nothing expired"
        allPages((from) => read(client.from("product_finish").select("id_product, item_left").gt("item_left", 0)
          .lt("expiry_date", dateField(new Date(), businessZone())).order("id").range(from, from + PAGE - 1)))
          .catch((e: unknown) => { expiredError = errorCode(e); return []; }),
      ]);
      const expired = new Map<number, number>();
      for (const b of old as { id_product: number; item_left: number | string }[]) expired.set(b.id_product, (expired.get(b.id_product) ?? 0) + Number(b.item_left));
      const photoOf = new Map((mains as (PhotoRow & { id_product: number })[]).filter(here).map((r) => [r.id_product, url(r.cloud_path)]));
      if (currency.error) throw fail(currency.error);
      if (onSale.error) throw fail(onSale.error);
      const sellable = new Set((onSale.data as number[] | null ?? []).map(Number));
      return {
        ...(expiredError ? { expiredError } : {}),
        currency: { code: currency.data?.code ?? "IQD" },
        sections: sections.map((s) => ({ id: s.id, name: s.name as LocalText })),
        products: (products as unknown as ProductRow[]).map((p) => {
          const price = one(p.product_price)?.price;
          const cost = one(p.product_prep)?.cost;
          const stock = Number(p.item_left);
          const photo = photoOf.get(p.id);
          return { id: p.id, idMenu: p.id_menu, name: p.name, unit: p.unit, isPrepared: p.is_prepared, isActive: p.is_active,
            price: price == null ? null : Number(price), cost: cost == null ? null : Number(cost), stock, description: p.description ?? null,
            onSale: sellable.has(p.id),
            ...(photo ? { photo } : {}),
            ...(expired.has(p.id) ? { expired: expired.get(p.id) } : {}),
            // shortcut: a sale also locks them (fn_product_lock_fields), which this page cannot read; the save then
            // answers PRODUCT_LOCKED with its own message. Read sales here if owners trip over it.
            locked: stock > 0 || cost != null };
        }),
      };
    },
    async sections() {
      const read = async <T,>(q: PromiseLike<{ data: T[] | null; error: { message: string } | null }>) => {
        const r = await withTimeout(Promise.resolve(q));
        if (r.error) throw fail(r.error);
        return r.data ?? [];
      };
      const [sections, currency, held] = await Promise.all([
        allPages((from) => read(client.from("menu").select("id, name").eq("is_deleted", false).order("id").range(from, from + PAGE - 1))),
        withTimeout(Promise.resolve(client.from("currency").select("code").eq("is_base", true).maybeSingle())),
        // only each product's section: how many each one holds (SECTION EMPTY RULE)
        allPages((from) => read(client.from("product").select("id_menu").eq("is_deleted", false).order("id").range(from, from + PAGE - 1))),
      ]);
      if (currency.error) throw fail(currency.error);
      const count = (id: number) => held.filter((p) => p.id_menu === id).length;
      return { currency: { code: currency.data?.code ?? "IQD" },
        sections: sections.map((s) => ({ id: s.id, name: s.name as LocalText, count: count(s.id) })) };
    },
    // the Menu table: one page sorted, searched and counted by the database (list_menu_products, TABLE READ RULE)
    async list(q) {
      const { data, error } = await withTimeout(Promise.resolve(client.rpc("list_menu_products", { p_id_menu: q.idMenu, p_search: q.search,
        p_sort: q.sort, p_descending: q.descending, p_language: q.language, p_offset: q.offset,
        p_on_sale: q.onSale })));
      if (error) throw fail(error);
      const page = data as { rows: { id: number; id_menu: number; name: LocalText; section: LocalText; unit: Unit; is_prepared: boolean; is_active: boolean;
        price: number | string | null; cost: number | string | null; stock: number | string; locked: boolean; description: LocalText | null;
        on_sale: boolean; barcode: string | null; reasons: SaleReason[] }[]; total: number; costs_seen: boolean };
      return { total: page.total, costsSeen: page.costs_seen, rows: page.rows.map((p) => ({ id: p.id, idMenu: p.id_menu, name: p.name, section: p.section,
        unit: p.unit, isPrepared: p.is_prepared, isActive: p.is_active, price: p.price == null ? null : Number(p.price),
        cost: p.cost == null ? null : Number(p.cost), stock: Number(p.stock), locked: p.locked, description: p.description ?? null,
        onSale: p.on_sale, reasons: p.reasons, barcode: p.barcode ?? null })) };
    },
    async addSection(requestKey, name) { return (await call("create_menu", { p_request_key: requestKey, p_name: fullName(name) })).id; },
    async renameSection(id, name) { await call("update_menu", { p_id_menu: id, p_name: fullName(name), p_is_deleted: false }); },
    async removeSection(s) { await call("update_menu", { p_id_menu: s.id, p_name: fullName(s.name), p_is_deleted: true }); },
    async addProduct(requestKey, p) {
      return (await call("create_product", { p_request_key: requestKey, p_id_menu: p.idMenu, p_name: fullName(p.name),
        p_unit: p.unit })).id;   // always made by the business (0357)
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
    async setDescription(id, description) { await call("set_product_description", { p_id_product: id, p_description: description }); },
    async setBarcode(id, barcode) { await call("set_product_barcode", { p_id_product: id, p_barcode: barcode }); },
    // photos: the row through its functions, the file in the 'products' bucket (public to read, 0224) at the path the database built
    async photos(idProduct) {
      const data = await allPages(async (from) => {
        const r = await withTimeout(Promise.resolve(client.from("product_img").select("id, cloud_path, is_main, is_uploaded, local_path")
          .eq("id_product", idProduct).order("is_main", { ascending: false }).order("id").range(from, from + PAGE - 1)));
        if (r.error) throw fail(r.error);
        return r.data ?? [];
      });
      if (!data?.length) return [];
      return data.filter((r) => lost(r) || here(r))
        .map((r) => ({ id: r.id, isMain: r.is_main, lost: lost(r), url: lost(r) ? "" : url(r.cloud_path) }));
    },
    async addPhoto(idProduct, file) {
      const { count, error } = await withTimeout(Promise.resolve(client.from("product_img").select("id", { count: "exact", head: true })
        .eq("id_product", idProduct).eq("is_main", true)));
      if (error) throw fail(error);
      const row = await call("add_product_image", { p_id_product: idProduct, p_is_main: !count }) as unknown as { id: number; cloud_path: string };
      try {
        // an upload can take longer than a click (300 KB over the shop's Wi-Fi)
        const up = await withTimeout(client.storage.from("products").upload(row.cloud_path, file, { contentType: "image/webp", upsert: true }), 30_000);
        if (up.error) {
          const err = fail(up.error);
          throw err.code === "UNKNOWN" ? new DbError("UPLOAD_FAILED", up.error.message) : err;
        }
        await call("mark_product_image_uploaded", { p_id_product_img: row.id });
      } catch (e) {
        // the row would hold one of the 3 places with no photo behind it: take it away again (best effort; a file that
        // still arrives after a TIMEOUT stays in the bucket unseen, no row points to it)
        await withTimeout(Promise.resolve(client.rpc("delete_product_image", { p_id_product_img: row.id }))).catch(() => undefined);
        const err = e instanceof DbError ? e : fail(e);
        throw err.code === "UNKNOWN" ? new DbError("UPLOAD_FAILED", String(e)) : err;
      }
    },
    async removePhoto(id) {
      const gone = await call("delete_product_image", { p_id_product_img: id }) as unknown as { cloud_path: string };
      // shortcut: a file whose delete fails stays in the bucket unseen (no row points to it); add a nightly sweep if it grows
      await withTimeout(Promise.resolve(client.storage.from("products").remove([gone.cloud_path]))).catch(() => undefined);
    },
  };
}
