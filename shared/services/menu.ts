// shared/services/menu.ts — what the Menu page needs from the database: the business's menu sections (sql/tables/menu.sql)
// and its products with their price and, for a dish made in the kitchen, its cost (product, product_price, product_prep),
// and the functions that change them (create_menu, update_menu, create_product, update_product, set_product_price,
// set_product_prep_cost; every one needs the manage_menu permission). The page knows only this interface;
// services.container.ts picks the real one (Supabase) or the pretend one (mock).
import type { LocalText } from "./text.ts";

/** What ONE unit of a product is (sql enum product_unit); every quantity of it is in this unit. */
export const UNITS = ["portion", "piece", "kg", "g", "l", "ml", "tray"] as const;
export type Unit = (typeof UNITS)[number];

/** A menu section: it prints its own tickets (kitchen, bar). */
export type MenuSection = { id: number; name: LocalText };

/** A product. Money in the base currency's smallest unit. `price` null: not sold yet. `cost` only for one made in the
 *  kitchen (isPrepared). `stock`: units left, only for one sold from stock. `locked`: its unit and kind can no longer
 *  change (it has stock, a cost or a sale: PRODUCT_LOCKED). */
export type MenuProduct = {
  id: number; idMenu: number; name: LocalText; unit: Unit; isPrepared: boolean; isActive: boolean;
  price: number | null; cost: number | null; stock: number; locked: boolean;
};

export type MenuData = { currency: { code: string; decimals: number }; sections: MenuSection[]; products: MenuProduct[] };

/** What the person chooses for a product (MINIMUM INPUT RULE: never a total, a business or a staff member). */
export type ProductInput = { idMenu: number; name: LocalText; unit: Unit; isPrepared: boolean };

export interface MenuDb {
  /** The sections and products still in use (removed ones are left out), sections in the order they were made. */
  load(): Promise<MenuData>;
  /** Errors: NO_PERMISSION, INVALID_VALUE, SUBSCRIPTION_EXPIRED, REQUEST_KEY_*. Returns the new section's id. */
  addSection(requestKey: string, name: LocalText): Promise<number>;
  renameSection(id: number, name: LocalText): Promise<void>;
  /** Removes a section (soft delete). Errors: NOT_FOUND, NO_PERMISSION. */
  removeSection(section: MenuSection): Promise<void>;
  /** Errors: NOT_FOUND (the section was removed), INVALID_VALUE, NO_PERMISSION, SUBSCRIPTION_EXPIRED. Returns the id. */
  addProduct(requestKey: string, product: ProductInput): Promise<number>;
  /** Errors: PRODUCT_LOCKED (unit or kind changed after stock, a cost or a sale), NOT_FOUND, INVALID_VALUE. */
  updateProduct(id: number, product: ProductInput & { isActive: boolean }): Promise<void>;
  /** Removes a product (soft delete: old bills keep it). */
  removeProduct(product: MenuProduct): Promise<void>;
  /** Errors: NEGATIVE_VALUE, NOT_FOUND. Lines already on bills keep their price. */
  setPrice(id: number, price: number): Promise<void>;
  /** Only a product made in the kitchen. Errors: INVALID_VALUE, NEGATIVE_VALUE, NOT_FOUND. */
  setCost(id: number, cost: number): Promise<void>;
}

/** The database needs the name in all four languages (CHECK menu/product name ?& en, ar, syr, ku); a language the
 *  owner left empty is saved empty, and every screen shows another filled one instead (pickText). */
export const fullName = (name: LocalText) => ({ en: name.en?.trim() ?? "", ar: name.ar?.trim() ?? "", syr: name.syr?.trim() ?? "", ku: name.ku?.trim() ?? "" });
