// shared/services/mock/menu.ts — a pretend restaurant menu, so the Menu page can be built and tested with no database
// (CLAUDE.md section 5: every interface has a mock). It answers like the database functions: the same checks, the same
// error codes (NOT_FOUND, PRODUCT_LOCKED, NEGATIVE_VALUE, INVALID_VALUE, NAME_REQUIRED, SECTION_NOT_EMPTY: NAME FILLED RULE and
// SECTION EMPTY RULE), and a request key makes a repeated "add"
// return the first one (REQUEST KEY RULE). One dish has already been sold, so its unit and kind are locked.
import { pickText } from "../text.ts";
import { DbError } from "../errors.ts";
import { fullName, type MenuPhoto, type MenuDb, type MenuProduct, type MenuSection, type ProductInput } from "../menu.ts";

type Row = MenuProduct & { removed: boolean; sold: boolean };

/** NAME FILLED RULE (fn_name_filled): something other than blanks in at least one language. */
const filled = (n: Record<string, string | undefined>) => Object.values(n).some((v) => /\S/.test(v ?? ""));

export function mockMenu({ delayMs = 350 }: { delayMs?: number } = {}): MenuDb {
  const sections: (MenuSection & { removed: boolean })[] = [
    { id: 1, name: { en: "Kitchen", ar: "المطبخ" }, removed: false },
    { id: 2, name: { en: "Drinks", ar: "المشروبات" }, removed: false },
  ];
  const product = (id: number, idMenu: number, en: string, ar: string, unit: Row["unit"], price: number | null,
    extra: Partial<Row> = {}): Row => ({ id, idMenu, name: { en, ar }, unit, isPrepared: true, isActive: true, price, cost: null,
      stock: 0, locked: false, removed: false, sold: false, description: null, ...extra });
  const products: Row[] = [
    product(1, 1, "Grilled chicken", "دجاج مشوي", "portion", 15000, { cost: 6500, sold: true, description: { en: "With garlic sauce and pickles", ar: "مع صلصة الثوم والمخلل" } }),
    product(2, 1, "Kebab", "كباب", "portion", 14000, { sold: true }),
    product(3, 1, "Hummus", "حمص", "portion", 5000),
    product(4, 1, "Falafel", "فلافل", "portion", 4000, { isActive: false }),
    product(5, 2, "Tea", "شاي", "piece", 1500),
    product(6, 2, "Cola can", "كولا علبة", "piece", 1000, { isPrepared: false, stock: 46 }),
    product(7, 2, "Fresh orange juice", "عصير برتقال طازج", "piece", null),
  ];
  const keys = new Map<string, number>();
  const photos = new Map<number, MenuPhoto[]>();
  let photoId = 0;
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const find = (id: number) => {
    const p = products.find((x) => x.id === id);
    if (!p) throw new DbError("NOT_FOUND");
    return p;
  };
  const isLocked = (p: Row) => p.stock > 0 || p.cost !== null || p.sold;
  const view = (p: Row): MenuProduct => {
    const { removed: _r, sold: _s, ...rest } = p;
    return { ...rest, name: { ...p.name }, description: p.description && { ...p.description }, locked: isLocked(p) };
  };
  const once = (key: string, make: () => number) => {
    const done = keys.get(key);
    if (done !== undefined) return done;
    const id = make();
    keys.set(key, id);
    return id;
  };

  return {
    load: () => wait(() => ({
      currency: { code: "IQD", decimals: 0 },
      sections: sections.filter((s) => !s.removed).map((s) => ({ id: s.id, name: { ...s.name } })),
      products: products.filter((p) => !p.removed).map(view),
    })),
    sections: () => wait(() => ({ currency: { code: "IQD", decimals: 0 },
      sections: sections.filter((s) => !s.removed).map((s) => ({ id: s.id, name: { ...s.name },
        count: products.filter((p) => !p.removed && p.idMenu === s.id).length })) })),
    // as list_menu_products: the chosen section, the search in every language, the chosen column (empty last), then id, 50 a page
    list: (q) => wait(() => {
      if (q.idMenu !== null && !sections.some((s) => s.id === q.idMenu && !s.removed)) throw new DbError("NOT_FOUND");
      const needle = q.search.trim().toLowerCase();
      const sec = (id: number) => sections.find((s) => s.id === id)!.name;
      const rows = products.filter((p) => !p.removed && (q.idMenu === null || p.idMenu === q.idMenu)
        && (!needle || Object.values(p.name).some((n) => n?.toLowerCase().includes(needle)))).map((p) => ({ ...view(p), section: { ...sec(p.idMenu) } }));
      const key = (p: (typeof rows)[number]): string | number | null => ({ name: pickText(p.name, q.language), section: pickText(p.section, q.language),
        kind: p.isPrepared ? 1 : 0, price: p.price, cost: p.cost, stock: p.stock })[q.sort];
      rows.sort((a, b) => {
        const ka = key(a), kb = key(b);
        if (ka === null || kb === null) return ka === kb ? a.id - b.id : ka === null ? 1 : -1;
        const c = typeof ka === "number" ? ka - (kb as number) : String(ka).localeCompare(String(kb));
        return c !== 0 ? (q.descending ? -c : c) : a.id - b.id;
      });
      return { rows: rows.slice(q.offset, q.offset + 50), total: rows.length, costsSeen: true };
    }),
    addSection: (key, name) => wait(() => once(key, () => {
      if (!filled(name)) throw new DbError("NAME_REQUIRED");
      const id = Math.max(0, ...sections.map((s) => s.id)) + 1;
      sections.push({ id, name: fullName(name), removed: false });
      return id;
    })),
    renameSection: (id, name) => wait(() => {
      const s = sections.find((x) => x.id === id);
      if (!s) throw new DbError("NOT_FOUND");
      if (JSON.stringify(fullName(name)) !== JSON.stringify(fullName(s.name)) && !filled(name)) throw new DbError("NAME_REQUIRED");
      s.name = fullName(name);
    }),
    removeSection: (section) => wait(() => {
      const s = sections.find((x) => x.id === section.id);
      if (!s) throw new DbError("NOT_FOUND");
      if (products.some((p) => p.idMenu === s.id && !p.removed)) throw new DbError("SECTION_NOT_EMPTY");
      s.removed = true;
    }),
    addProduct: (key, p: ProductInput) => wait(() => once(key, () => {
      if (!filled(p.name)) throw new DbError("NAME_REQUIRED");
      if (!sections.some((s) => s.id === p.idMenu && !s.removed)) throw new DbError("NOT_FOUND");
      const id = Math.max(0, ...products.map((x) => x.id)) + 1;
      products.push({ id, idMenu: p.idMenu, name: fullName(p.name), unit: p.unit, isPrepared: p.isPrepared, isActive: true,
        price: null, cost: null, stock: 0, locked: false, removed: false, sold: false, description: null });
      return id;
    })),
    updateProduct: (id, p) => wait(() => {
      const row = find(id);
      if (row.removed) throw new DbError("INVALID_VALUE");   // a removed product is never brought back
      if (JSON.stringify(fullName(p.name)) !== JSON.stringify(fullName(row.name)) && !filled(p.name)) throw new DbError("NAME_REQUIRED");
      // a product moves only into a section still in use (or stays in its own)
      if (!sections.some((s) => s.id === p.idMenu && (!s.removed || s.id === row.idMenu))) throw new DbError("NOT_FOUND");
      if ((p.unit !== row.unit || p.isPrepared !== row.isPrepared) && isLocked(row)) throw new DbError("PRODUCT_LOCKED");
      Object.assign(row, { idMenu: p.idMenu, name: fullName(p.name), unit: p.unit, isPrepared: p.isPrepared, isActive: p.isActive });
    }),
    removeProduct: (p) => wait(() => { find(p.id).removed = true; }),
    setPrice: (id, price) => wait(() => {
      const row = find(id);
      if (!Number.isInteger(price) || price < 0) throw new DbError("NEGATIVE_VALUE");
      row.price = price;
    }),
    setCost: (id, cost) => wait(() => {
      const row = find(id);
      if (!row.isPrepared) throw new DbError("INVALID_VALUE");
      if (!Number.isInteger(cost) || cost < 0) throw new DbError("NEGATIVE_VALUE");
      row.cost = cost;
    }),
    // the line under the name: each language at most 120 characters; empty texts are dropped, nothing left clears it
    setDescription: (id, d) => wait(() => {
      const row = find(id);
      if (row.removed) throw new DbError("NOT_FOUND");
      const kept = Object.fromEntries(Object.entries(d ?? {}).filter(([, v]) => v?.trim()));
      if (Object.values(kept).some((v) => v!.length > 120)) throw new DbError("DESCRIPTION_TOO_LONG");
      row.description = Object.keys(kept).length ? kept : null;
    }),
    // photos: at most 3 per product (MAX_IMAGES), the first one main; a removed main leaves the next one first
    photos: (idProduct) => wait(() => { find(idProduct); return (photos.get(idProduct) ?? []).map((p) => ({ ...p })); }),
    addPhoto: (idProduct, file) => wait(() => {
      find(idProduct);
      const list = photos.get(idProduct) ?? [];
      if (list.length >= 3) throw new DbError("MAX_IMAGES");
      list.push({ id: ++photoId, url: `mock:${file.size}`, isMain: list.length === 0, lost: false });
      photos.set(idProduct, list);
    }),
    removePhoto: (id) => wait(() => {
      for (const [k, list] of photos) {
        const i = list.findIndex((p) => p.id === id);
        if (i >= 0) { list.splice(i, 1); photos.set(k, list); return; }
      }
      throw new DbError("NOT_FOUND");
    }),
  };
}
