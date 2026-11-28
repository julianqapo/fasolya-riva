// shared/services/mock/suppliers.ts — pretend suppliers and invoices, so the Suppliers page can be built and tested with
// no database (CLAUDE.md section 5). It answers like the database functions: a name 1 to 200 characters
// (INVALID_VALUE), stock only for a product not made in the kitchen (PRODUCT_IS_PREPARED), an amount above 0
// (NEGATIVE_VALUE), a method exactly when money moves (INVALID_VALUE), never paid above the invoice (OVERPAY) nor
// refunded below 0 (REFUND_TOO_BIG), a cancelled row only once (ALREADY_CANCELLED), and a request key makes a
// repeated add or payment count once. Dollars count in dinars at the pretend rate.
import { supplierPage } from "../suppliers.ts";
import { DbError } from "../errors.ts";
import type { Currency, Discount, PaymentMethod } from "../bills.ts";
import type { StockProduct, Supplier, SuppliersDb, InvoiceMoneyType } from "../suppliers.ts";

const IQD: Currency = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };
const USD: Currency = { id: 2, code: "USD", symbol: "$", decimals: 2, isBase: false };
const RATE = 1310;   // 1 USD = 1,310 IQD; a dollar cent is 13.1 dinars (the same as mock/bills.ts)
const CUR = [IQD, USD];

/** Products kept in stock (the pretend menu's Cola can, and kitchen supplies); 1 is made in the kitchen. */
const STOCK: StockProduct[] = [
  { id: 6, name: { en: "Cola can", ar: "كولا علبة" }, unit: "piece" },
  { id: 9, name: { en: "Chicken", ar: "دجاج" }, unit: "kg" },
  { id: 10, name: { en: "Rice", ar: "رز" }, unit: "kg" },
  { id: 11, name: { en: "Cooking oil", ar: "زيت طبخ" }, unit: "l" },
];

type Inv = { id: number; number: number; idSupplier: number; idCurrency: number; createdAt: Date; discount: Discount | null;
  batches: { id: number; idProduct: number; quantity: number; totalCost: number; expiry: string | null; createdAt: Date }[];
  money: { id: number; type: InvoiceMoneyType; method: PaymentMethod | null; amount: number; idCurrency: number; note: string | null;
    isReversal: boolean; createdAt: Date }[] };

export function mockSuppliers({ delayMs = 300, now = () => Date.now() }: { delayMs?: number; now?: () => number } = {}): SuppliersDb {
  const people: (Omit<Supplier, "due"> & { removed: boolean })[] = [
    { id: 1, name: "Baghdad Meats", email: "orders@bmeats.example", isActive: true, removed: false },
    { id: 2, name: "Fresh Farm", email: null, isActive: true, removed: false },
  ];
  let seq = 100;
  const day = (n: number) => new Date(now() - n * 86_400_000);
  const invoices: Inv[] = [
    { id: 1, number: 1, idSupplier: 1, idCurrency: 1, createdAt: day(6), discount: null,
      batches: [{ id: ++seq, idProduct: 9, quantity: 20, totalCost: 140000, expiry: null, createdAt: day(6) }],
      money: [{ id: ++seq, type: "payment", method: "cash", amount: 100000, idCurrency: 1, note: null, isReversal: false, createdAt: day(5) }] },
    { id: 2, number: 2, idSupplier: 2, idCurrency: 2, createdAt: day(2), discount: null,
      batches: [{ id: ++seq, idProduct: 10, quantity: 25, totalCost: 3000, expiry: null, createdAt: day(2) }], money: [] },
  ];
  const keys = new Map<string, number>();
  const reversed = new Set<number>();
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const once = (key: string, make: () => number) => { const d = keys.get(key); if (d !== undefined) return d; const v = make(); keys.set(key, v); return v; };
  const cur = (id: number) => { const c = CUR.find((x) => x.id === id); if (!c) throw new DbError("NOT_FOUND"); return c; };
  // an amount in one currency, in another (through the base currency)
  const convert = (amount: number, from: number, to: number) => {
    if (from === to) return amount;
    const base = from === USD.id ? amount * RATE / 100 : amount;
    return Math.round(to === USD.id ? base * 100 / RATE : base);
  };
  const totals = (i: Inv) => {
    const total = i.batches.reduce((s, b) => s + b.totalCost, 0);
    const off = !i.discount ? 0 : i.discount.type === "amount" ? i.discount.value : Math.round(total * i.discount.value / 100);
    const paid = i.money.filter((m) => !m.isReversal && !reversed.has(m.id))
      .reduce((s, m) => s + (m.type === "refund" ? -1 : 1) * convert(m.amount, m.idCurrency, i.idCurrency), 0);
    return { total, finalTotal: Math.max(0, total - off), paid };
  };
  const view = (i: Inv) => { const t = totals(i); return { id: i.id, number: i.number, idSupplier: i.idSupplier, currency: cur(i.idCurrency), ...t,
    isPaid: t.paid >= t.finalTotal, createdAt: i.createdAt }; };
  const findInv = (id: number) => { const i = invoices.find((x) => x.id === id); if (!i) throw new DbError("NOT_FOUND"); return i; };
  const due = (id: number) => invoices.filter((i) => i.idSupplier === id)
    .reduce((s, i) => { const t = totals(i); return s + convert(Math.max(0, t.finalTotal - t.paid), i.idCurrency, IQD.id); }, 0);
  const nameOk = (n: string) => n.trim().length >= 1 && n.trim().length <= 200;

  return {
    currencies: () => wait(() => ({ base: IQD, currencies: CUR })),
    page: (q) => wait(() => supplierPage(people.filter((p) => !p.removed).map(({ removed: _r, ...p }) => ({ ...p, due: due(p.id),
      invoices: invoices.filter((i) => i.idSupplier === p.id).length })), q)),
    load: () => wait(() => ({ base: IQD, currencies: CUR,
      suppliers: people.filter((p) => !p.removed).map(({ removed: _r, ...p }) => ({ ...p, due: due(p.id) }))
        .sort((a, b) => Number(b.due > 0) - Number(a.due > 0) || a.name.localeCompare(b.name)) })),
    addSupplier: (key, name, email) => wait(() => once(key, () => {
      if (!nameOk(name)) throw new DbError("INVALID_VALUE");
      const id = Math.max(0, ...people.map((p) => p.id)) + 1;
      people.push({ id, name: name.trim(), email, isActive: true, removed: false });
      return id;
    })),
    updateSupplier: (s, n) => wait(() => {
      const p = people.find((x) => x.id === s.id);
      if (!p) throw new DbError("NOT_FOUND");
      if (!nameOk(n.name) || (p.removed && !n.removed)) throw new DbError("INVALID_VALUE");
      Object.assign(p, { name: n.name.trim(), email: n.email, isActive: n.isActive, removed: n.removed });
    }),
    invoices: (idSupplier) => wait(() => invoices.filter((i) => i.idSupplier === idSupplier).map(view)
      .sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime())),
    invoice: (id) => wait(() => {
      const i = findInv(id);
      return { invoice: view(i), discount: i.discount,
        batches: i.batches.map((b) => { const p = STOCK.find((x) => x.id === b.idProduct); return { ...b, name: p?.name ?? {}, unit: p?.unit ?? null }; }),
        money: i.money.map(({ idCurrency, ...m }) => ({ ...m, currency: cur(idCurrency), cancelled: reversed.has(m.id) })) };
    }),
    stockProducts: () => wait(() => STOCK.map((p) => ({ ...p }))),
    addInvoice: (key, idSupplier, idCurrency) => wait(() => once(key, () => {
      const p = people.find((x) => x.id === idSupplier && !x.removed && x.isActive);
      if (!p) throw new DbError("NOT_FOUND");
      cur(idCurrency);
      const id = Math.max(0, ...invoices.map((i) => i.id)) + 1;
      invoices.push({ id, number: Math.max(0, ...invoices.map((i) => i.number)) + 1, idSupplier, idCurrency, createdAt: new Date(now()),
        discount: null, batches: [], money: [] });
      return id;
    })),
    receive: (key, idInvoice, idProduct, quantity, totalCost, expiry) => wait(() => { once(key, () => {
      const i = findInv(idInvoice);
      if (idProduct === 1) throw new DbError("PRODUCT_IS_PREPARED");
      if (!STOCK.some((p) => p.id === idProduct)) throw new DbError("NOT_FOUND");
      if (!(quantity > 0) || !(totalCost >= 0)) throw new DbError("NEGATIVE_VALUE");
      i.batches.push({ id: ++seq, idProduct, quantity, totalCost, expiry, createdAt: new Date(now()) });
      return 1;
    }); }),
    pay: (key, idInvoice, type, amount, idCurrency, method, note) => wait(() => { once(key, () => {
      const i = findInv(idInvoice);
      if (!(amount > 0)) throw new DbError("NEGATIVE_VALUE");
      if ((type === "write_off") !== (method === null)) throw new DbError("INVALID_VALUE");
      cur(idCurrency);
      const t = totals(i);
      const inInvoice = convert(amount, idCurrency, i.idCurrency);
      if (type !== "refund" && t.paid + inInvoice > t.finalTotal) throw new DbError("OVERPAY");
      if (type === "refund" && t.paid - inInvoice < 0) throw new DbError("REFUND_TOO_BIG");
      i.money.push({ id: ++seq, type, method, amount, idCurrency, note: note?.trim() || null, isReversal: false, createdAt: new Date(now()) });
      return 1;
    }); }),
    cancelMoney: (id, _note) => wait(() => {
      const i = invoices.find((x) => x.money.some((m) => m.id === id));
      if (!i) throw new DbError("NOT_FOUND");
      const m = i.money.find((x) => x.id === id)!;
      if (m.isReversal) throw new DbError("ALREADY_A_REVERSAL");
      if (reversed.has(id)) throw new DbError("ALREADY_CANCELLED");
      reversed.add(id);
      i.money.push({ ...m, id: ++seq, isReversal: true, createdAt: new Date(now()) });
    }),
    setDiscount: (idInvoice, d) => wait(() => {
      const i = findInv(idInvoice);
      if (!(d.value > 0)) throw new DbError("NEGATIVE_VALUE");
      if (!Number.isInteger(d.value) || (d.type === "percent" && d.value > 100)) throw new DbError("INVALID_VALUE");
      const before = i.discount;
      i.discount = { ...d };
      const t = totals(i);
      if (t.paid > t.finalTotal) { i.discount = before; throw new DbError("OVERPAY"); }
    }),
    removeDiscount: (idInvoice) => wait(() => {
      const i = findInv(idInvoice);
      if (!i.discount) throw new DbError("NOT_FOUND");
      i.discount = null;
    }),
  };
}
