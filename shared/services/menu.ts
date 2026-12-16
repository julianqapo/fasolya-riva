// shared/services/menu.ts — what the Menu page needs from the database: the business's menu sections (sql/tables/menu.sql)
// and its products with their price and, for a dish made in the kitchen, its cost (product, product_price, product_prep),
// and the functions that change them (create_menu, update_menu, create_product, update_product, set_product_price,
// set_product_prep_cost, and a product's photos: add_product_image, mark_product_image_uploaded, delete_product_image;
// every one needs the manage_menu permission). The page knows only this interface;
// services.container.ts gives it the Supabase one.
import type { LocalText } from "./text.ts";

/** What ONE unit of a product is (sql enum product_unit); every quantity of it is in this unit. */
// UNIT RULE (owner, 2026-12-16): piece, kilo, litre only; portion, tray, gram and millilitre are gone
// (existing rows became piece, kilo or litre, 0366). Piece is whole numbers only, refused in the database.
export const UNITS = ["piece", "kg", "l"] as const;
export type Unit = (typeof UNITS)[number];

/** A menu section: it prints its own tickets (kitchen, bar). */
export type MenuSection = { id: number; name: LocalText };

/** A product. Money is a plain number in the base currency. `price` null: not sold yet. `cost` only for one made in the
 *  kitchen (isPrepared). `stock`: units left, only for one sold from stock. `locked`: its unit and kind can no longer
 *  change (it has stock, a cost or a sale: PRODUCT_LOCKED). */
export type MenuProduct = {
  id: number; idMenu: number; name: LocalText; unit: Unit; isPrepared: boolean; isActive: boolean;
  price: number | null; cost: number | null; stock: number; locked: boolean;
  /** It can be sold now: active, a price, and a kitchen cost (made here) or stock (bought). The Bill shows only these
   *  (list_products_on_sale; owner, 2026-12-13: "if a product can't be ordered, then it should not appear in the menu"). */
  onSale: boolean;
  /** One short line under the dish's name in the customer app's menu, per language (at most 120 characters each), or none. */
  description: LocalText | null;
  /** Units left that are past their expiry date, only from `load()` and only when there are some: the Bill warns before it is
   *  served, since a sale takes the soonest expiry first (EXPIRED STOCK RULE; owner, 2026-12-15). */
  expired?: number;
  /** Its main photo's address, only from `load()` (the Bill's dish squares; owner, 2026-12-13); none: no photo, or not here yet. */
  photo?: string;
  /** The code on its box (product.barcode, INVOICE LINES RULE), only from `list()`: none when no code is saved. */
  barcode?: string | null;
};

export type MenuData = { currency: { code: string }; sections: MenuSection[]; products: MenuProduct[];
  /** Only from `load()`, and only when the batches past their expiry date could not be read: that read's error code. The menu
   *  still opens, but no dish can show its `expired` warning, so the Bill says so (CLEAR ERRORS; 2026-12-15). Why: a failed read
   *  looked like "nothing expired". Example: product_finish.item_left 4, expiry_date yesterday, the read timed out, and the
   *  chicken showed no warning. */
  expiredError?: string };

/** What the person chooses for a product (MINIMUM INPUT RULE: never a total, a business or a staff member). */
export type ProductInput = { idMenu: number; name: LocalText; unit: Unit; isPrepared: boolean };
/** A new product from the Menu page: always made by the business (MENU MAKES PREPARED RULE, 0357); a bought one comes in on
 *  a supplier's paper (SuppliersDb.addInvoiceWithStock, receiveLines). */
export type NewProduct = Omit<ProductInput, "isPrepared">;

/** The Menu table's columns the database sorts by (list_menu_products, TABLE READ RULE); cost only for a login that may
 *  see kitchen costs. */
export type MenuSort = "name" | "section" | "kind" | "price" | "cost" | "stock";
/** What the person chose for the table (a section or all, a search, a column and its way) and how many rows the screen has. */
export type MenuQuery = { idMenu: number | null; search: string; sort: MenuSort; descending: boolean; language: "en" | "ar" | "syr" | "ku";
  offset: number;
  /** The filter: only what is on sale (true), only what is not (false), or all (null). */
  onSale: boolean | null };
/** Why a product cannot be sold, besides the owner's own Active switch (fn_sale_reasons): no price, no kitchen cost (made
 *  here), none in stock (bought). */
export type SaleReason = "no_price" | "no_cost" | "no_stock";
/** One page of the Menu table: up to 50 products (with their section's name and why each is not on sale), how many match,
 *  and whether costs show. */
export type MenuPage = { rows: (MenuProduct & { section: LocalText; reasons: SaleReason[] })[]; total: number; costsSeen: boolean };

/** A product's photo (product_img): a link that shows it for a while, and whether it is the one the menu shows first.
 *  At most 3 per product (MAX_IMAGES). lost: its file is nowhere (it never reached the shop PC or the cloud: IMAGE_LOST), so
 *  it has no link and the Menu page says "Photo lost" with Remove, instead of hiding it while it holds one of the 3 places. */
export type MenuPhoto = { id: number; url: string; isMain: boolean; lost: boolean };

export interface MenuDb {
  /** The sections and products still in use (removed ones are left out), sections in the order they were made. The Bill
   *  reads it whole (its dish picker); the Menu page uses sections and list. */
  load(): Promise<MenuData>;
  /** The sections (each with how many products it holds, so a section that is not empty is never offered for removal)
   *  and the base currency, without the products: the Menu page's chips and windows. */
  sections(): Promise<{ currency: MenuData["currency"]; sections: (MenuSection & { count: number })[] }>;
  /** One page of the Menu table, sorted, searched and counted by the database (list_menu_products, TABLE READ RULE).
   *  Errors: NO_PERMISSION (sort by kitchen cost without the permission), NOT_FOUND (a section removed), INVALID_VALUE. */
  list(q: MenuQuery): Promise<MenuPage>;
  /** Errors: NO_PERMISSION, INVALID_VALUE, SUBSCRIPTION_EXPIRED, REQUEST_KEY_*. Returns the new section's id. */
  addSection(requestKey: string, name: LocalText): Promise<number>;
  renameSection(id: number, name: LocalText): Promise<void>;
  /** Removes a section (soft delete). Errors: NOT_FOUND, NO_PERMISSION. */
  removeSection(section: MenuSection): Promise<void>;
  /** Errors: NOT_FOUND (the section was removed), INVALID_VALUE, NO_PERMISSION, SUBSCRIPTION_EXPIRED. Returns the id. */
  addProduct(requestKey: string, product: NewProduct): Promise<number>;
  /** Errors: PRODUCT_LOCKED (unit or kind changed after stock, a cost or a sale), NOT_FOUND, INVALID_VALUE. */
  updateProduct(id: number, product: ProductInput & { isActive: boolean }): Promise<void>;
  /** Removes a product (soft delete: old bills keep it). Errors: PRODUCT_HAS_STOCK (some is left in stock: take it out first),
   *  PRODUCT_ON_OPEN_BILL (sold from stock and on an open bill). */
  removeProduct(product: MenuProduct): Promise<void>;
  /** Errors: NEGATIVE_VALUE, NOT_FOUND. Lines already on bills keep their price. */
  setPrice(id: number, price: number): Promise<void>;
  /** Only a product made in the kitchen. Errors: INVALID_VALUE, NEGATIVE_VALUE, NOT_FOUND. */
  setCost(id: number, cost: number): Promise<void>;
  /** The line under the name in the customer app (set_product_description); null or no text clears it.
   *  Errors: DESCRIPTION_TOO_LONG (over 120 characters), NOT_FOUND, INVALID_VALUE, NO_PERMISSION. */
  setDescription(id: number, description: LocalText | null): Promise<void>;
  /** The code on its box (set_product_barcode, 0323): changed or, with null or no text, cleared, to correct a wrong one.
   *  Errors: BARCODE_INVALID, BARCODE_TAKEN (another product has it), NOT_FOUND, NO_PERMISSION. */
  setBarcode(id: number, barcode: string | null): Promise<void>;
  /** The product's uploaded photos, the main one first (a photo still uploading is left out: PHOTO PATH RULE). */
  photos(idProduct: number): Promise<MenuPhoto[]>;
  /** Adds a photo already made small and WebP (`renderEdit` in shared/ui/photo-edit.ts): add_product_image builds its path, the file is uploaded there,
   *  then mark_product_image_uploaded. The first photo becomes the main one. A failed upload removes its row again, so it
   *  never takes one of the 3 places. Errors: MAX_IMAGES, NOT_FOUND, NO_PERMISSION, UPLOAD_FAILED, TIMEOUT. */
  addPhoto(idProduct: number, file: Blob): Promise<void>;
  /** Removes a photo (delete_product_image), then its file. Errors: NOT_FOUND, NO_PERMISSION. */
  removePhoto(id: number): Promise<void>;
}

/** The database needs the name in all four languages (CHECK menu/product name ?& en, ar, syr, ku); a language the
 *  owner left empty is saved empty, and every screen shows another filled one instead (pickText). */
export const fullName = (name: LocalText) => ({ en: name.en?.trim() ?? "", ar: name.ar?.trim() ?? "", syr: name.syr?.trim() ?? "", ku: name.ku?.trim() ?? "" });
