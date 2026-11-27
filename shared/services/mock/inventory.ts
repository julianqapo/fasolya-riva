// shared/services/mock/inventory.ts — pretend stock, so the Inventory page can be built and tested with no database
// (CLAUDE.md section 5). It answers like the database functions: units out never above what a batch holds
// (INSUFFICIENT_STOCK), a return only from a bought batch (INVALID_VALUE), a sale is cancelled only by its bill
// (MOVEMENT_LINKED), a cancel only once (ALREADY_CANCELLED), a correction never below what already left the batch
// (BATCH_TOO_SMALL), only a batch nothing left can be deleted (BATCH_HAS_MOVEMENTS), and a request key counts once.
import { DbError } from "../errors.ts";
import type { Currency } from "../bills.ts";
import { pageOf, summary, type InventoryDb, type LossKind, type StockItem } from "../inventory.ts";

const IQD: Currency = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };
const USD: Currency = { id: 2, code: "USD", symbol: "$", decimals: 2, isBase: false };
const RATE = 1310;   // 1 USD = 1,310 IQD (the same pretend rate as the other mocks)

type B = { id: number; idProduct: number; source: "purchase" | "production"; idInvoice: number | null; currency: Currency; quantity: number;
  totalCost: number; expiry: string | null; createdAt: Date };
type Mv = { id: number; idBatch: number; type: LossKind | "sold"; quantity: number; note: string | null; reverses: number | null; createdAt: Date };

export function mockInventory({ delayMs = 300, now = () => Date.now() }: { delayMs?: number; now?: () => number } = {}): InventoryDb {
  const drinks = { en: "Drinks", ar: "مشروبات" }, grills = { en: "Grills", ar: "مشويات" }, kitchen = { en: "Kitchen", ar: "المطبخ" };
  const items: Pick<StockItem, "id" | "name" | "section" | "unit" | "isActive">[] = [
    { id: 6, name: { en: "Cola can", ar: "كولا علبة" }, section: drinks, unit: "piece", isActive: true },
    { id: 9, name: { en: "Chicken", ar: "دجاج" }, section: grills, unit: "kg", isActive: true },
    { id: 10, name: { en: "Rice", ar: "رز" }, section: kitchen, unit: "kg", isActive: true },
    { id: 11, name: { en: "Cooking oil", ar: "زيت طبخ" }, section: kitchen, unit: "l", isActive: true },
  ];
  // 60 pantry items, so the table has more than one page of 50 to scroll (STRICT SCREEN RULES 18)
  const pantry = { en: "Pantry", ar: "المخزن" };
  for (let n = 1; n <= 60; n++) items.push({ id: 100 + n, name: { en: `Spice ${String(n).padStart(2, "0")}`, ar: `بهار ${n}` }, section: pantry, unit: "kg", isActive: true });
  const suppliers: Record<number, string> = { 1: "Al-Noor Farms", 2: "Baghdad Poultry" };
  let seq = 500;
  const day = (n: number) => new Date(now() - n * 86_400_000);
  const batches: B[] = [
    { id: ++seq, idProduct: 6, source: "purchase", idInvoice: 1, currency: IQD, quantity: 48, totalCost: 24000, expiry: "2027-03-01", createdAt: day(10) },
    { id: ++seq, idProduct: 9, source: "purchase", idInvoice: 1, currency: IQD, quantity: 20, totalCost: 140000, expiry: null, createdAt: day(6) },
    { id: ++seq, idProduct: 10, source: "purchase", idInvoice: 2, currency: USD, quantity: 25, totalCost: 3000, expiry: null, createdAt: day(2) },
    { id: ++seq, idProduct: 11, source: "production", idInvoice: null, currency: IQD, quantity: 5, totalCost: 12500, expiry: null, createdAt: day(1) },
  ];
  // each pantry item but every seventh bought once, with its own amount and price (ids from 1001, after the movements' ids)
  for (let n = 1; n <= 60; n++) if (n % 7) batches.push({ id: 1000 + n, idProduct: 100 + n, source: "purchase", idInvoice: 2, currency: IQD,
    quantity: (n % 5) + 1, totalCost: ((n * 37) % 40 + 1) * 1000, expiry: n % 3 ? null : `2027-0${(n % 9) + 1}-15`, createdAt: day(n % 9 + 1) });
  const moves: Mv[] = [
    { id: ++seq, idBatch: 501, type: "sold", quantity: 30, note: null, reverses: null, createdAt: day(3) },
    { id: ++seq, idBatch: 502, type: "consumed", quantity: 6, note: "Friday", reverses: null, createdAt: day(1) },
    { id: ++seq, idBatch: 502, type: "damaged", quantity: 0.5, note: "Dropped", reverses: null, createdAt: day(1) },
  ];
  const keys = new Set<string>();
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const reversed = () => new Set(moves.map((m) => m.reverses).filter((x): x is number => x !== null));
  // what left a batch: its movements, less those cancelled (a reversal brings the units back)
  const out = (idBatch: number) => { const r = reversed(); return moves.filter((m) => m.idBatch === idBatch && m.reverses === null && !r.has(m.id))
    .reduce((s, m) => s + m.quantity, 0); };
  const left = (b: B) => Math.round((b.quantity - out(b.id)) * 1000) / 1000;
  const find = (id: number) => { const b = batches.find((x) => x.id === id); if (!b) throw new DbError("NOT_FOUND"); return b; };
  const once = (key: string, act: () => void) => { if (keys.has(key)) return; act(); keys.add(key); };
  const toBase = (b: B, n: number) => (b.currency.id === USD.id ? Math.round(n * RATE / 100) : n);

  const all = () => items.map((i) => {
      const mine = batches.filter((b) => b.idProduct === i.id);
      return summary({ ...i, left: Math.round(mine.reduce((s, b) => s + left(b), 0) * 1000) / 1000 }, mine.filter((b) => left(b) > 0)
        .map((b) => ({ quantity: b.quantity, left: left(b), expiry: b.expiry, costBase: Math.round(toBase(b, b.totalCost) / b.quantity) })), true);
    });

  return {
    load: () => wait(() => ({ base: IQD, items: all() })),
    // the pretend owner sees costs; it sorts and pages as list_stock does
    list: (q) => wait(() => pageOf(all(), q, IQD, true)),
    product: (idProduct) => wait(() => {
      const mine = batches.filter((b) => b.idProduct === idProduct).sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime());
      const r = reversed();
      return {
        batches: mine.map((b) => ({ id: b.id, source: b.source, idInvoice: b.idInvoice, invoiceNumber: b.idInvoice,
          supplier: b.idInvoice === null ? null : suppliers[b.idInvoice] ?? null, currency: b.currency, quantity: b.quantity, left: left(b),
          totalCost: b.totalCost, costBase: Math.round(toBase(b, b.totalCost) / b.quantity), expiry: b.expiry, createdAt: b.createdAt })),
        movements: moves.filter((m) => m.type !== "sold" && mine.some((b) => b.id === m.idBatch))
          .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime())
          .map((m) => ({ id: m.id, idBatch: m.idBatch, type: m.type, quantity: m.quantity, note: m.note, isReversal: m.reverses !== null,
            cancelled: r.has(m.id), createdAt: m.createdAt })),
      };
    }),
    produce: (key, idProduct, quantity, totalCost, expiry) => wait(() => once(key, () => {
      if (idProduct === 1) throw new DbError("PRODUCT_IS_PREPARED");
      if (!items.some((i) => i.id === idProduct)) throw new DbError("NOT_FOUND");
      if (!(quantity > 0) || !(totalCost >= 0)) throw new DbError("NEGATIVE_VALUE");
      batches.push({ id: ++seq, idProduct, source: "production", idInvoice: null, currency: IQD, quantity, totalCost, expiry, createdAt: new Date(now()) });
    })),
    loss: (key, kind, idBatch, quantity, note) => wait(() => once(key, () => {
      const b = find(idBatch);
      if (!(quantity > 0)) throw new DbError("NEGATIVE_VALUE");
      if (kind === "returned_to_supplier" && b.source !== "purchase") throw new DbError("INVALID_VALUE");
      if (quantity > left(b)) throw new DbError("INSUFFICIENT_STOCK");
      moves.push({ id: ++seq, idBatch, type: kind, quantity, note: note?.trim() || null, reverses: null, createdAt: new Date(now()) });
    })),
    cancelMovement: (id, note) => wait(() => {
      const m = moves.find((x) => x.id === id);
      if (!m) throw new DbError("NOT_FOUND");
      if (m.reverses !== null) throw new DbError("ALREADY_A_REVERSAL");
      if (m.type === "sold") throw new DbError("MOVEMENT_LINKED");
      if (reversed().has(id)) throw new DbError("ALREADY_CANCELLED");
      moves.push({ ...m, id: ++seq, note: note.trim() || null, reverses: id, createdAt: new Date(now()) });
    }),
    correct: (idBatch, quantity, totalCost) => wait(() => {
      const b = find(idBatch);
      if (!(quantity > 0) || !(totalCost >= 0)) throw new DbError("NEGATIVE_VALUE");
      if (quantity < out(idBatch)) throw new DbError("BATCH_TOO_SMALL");
      Object.assign(b, { quantity, totalCost });
    }),
    removeBatch: (idBatch) => wait(() => {
      find(idBatch);
      if (moves.some((m) => m.idBatch === idBatch)) throw new DbError("BATCH_HAS_MOVEMENTS");
      batches.splice(batches.findIndex((b) => b.id === idBatch), 1);
    }),
  };
}
