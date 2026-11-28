// shared/services/mock/bills.ts — a pretend floor of tables with open bills, so the Floor, Bill and Kitchen pages can be
// built and tested with no database (CLAUDE.md section 5). It answers like the database functions: one open bill per
// table (a second open returns it), a closed or removed table refused (PLACE_UNAVAILABLE, PLACE_TAKEN), a closed bill
// refused (BILL_CLOSED), change only for cash (CHANGE_NEEDS_CASH), a bill closes only when settled (BILL_UNPAID), a
// write-off needs a note (NOTE_REQUIRED), and a request key makes a repeated add or payment count once.
import { DbError } from "../errors.ts";
import type { BillDetail, BillLine, BillMoney, BillsDb, Currency, Discount, KitchenLine, Place } from "../bills.ts";
import type { OrderType } from "../online-orders.ts";
import type { LocalText } from "../text.ts";

const IQD: Currency = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };
const USD: Currency = { id: 2, code: "USD", symbol: "$", decimals: 2, isBase: false };
const RATE = 1310;   // 1 USD = 1,310 IQD; a dollar cent is 13.1 dinars

/** The pretend menu's products (the same ids and prices as mock/menu.ts). */
const PRODUCTS: Record<number, { name: LocalText; price: number; sellable: boolean }> = {
  1: { name: { en: "Grilled chicken", ar: "دجاج مشوي" }, price: 15000, sellable: true },
  2: { name: { en: "Kebab", ar: "كباب" }, price: 14000, sellable: true },
  3: { name: { en: "Hummus", ar: "حمص" }, price: 5000, sellable: true },
  4: { name: { en: "Falafel", ar: "فلافل" }, price: 4000, sellable: false },
  5: { name: { en: "Tea", ar: "شاي" }, price: 1500, sellable: true },
  6: { name: { en: "Cola can", ar: "كولا علبة" }, price: 1000, sellable: true },
};

type Bill = { id: number; idPlace: number | null; orderType: OrderType; closed: boolean; discount: Discount | null; createdAt: Date;
  requestedAt?: Date | null;
  lines: (BillLine & { removed: boolean })[]; money: (Omit<BillMoney, "cancelled" | "currency"> & { idCurrency: number })[] };

export function mockBills({ delayMs = 300, now = () => Date.now() }: { delayMs?: number; now?: () => number } = {}): BillsDb {
  const places: (Place & { removed: boolean })[] = [1, 2, 3, 4, 5, 6, 7, 8].map((n) =>
    ({ id: n, number: n, label: null, available: n !== 8, removed: false }));
  let seq = 100;
  const at = (minAgo: number) => new Date(now() - minAgo * 60_000);
  const line = (idProduct: number, quantity: number, note: string | null, minAgo: number, isDone = false) =>
    ({ id: ++seq, idProduct, name: PRODUCTS[idProduct].name, quantity, price: PRODUCTS[idProduct].price, note, isDone, createdAt: at(minAgo), removed: false });
  const bills: Bill[] = [
    { id: 1, idPlace: 2, orderType: "on_site", closed: false, discount: null, createdAt: at(40), money: [],
      lines: [line(1, 2, "No onions", 38, true), line(5, 2, null, 38, true), line(3, 1, null, 12)] },
    { id: 2, idPlace: 5, orderType: "on_site", closed: false, discount: null, createdAt: at(15), money: [],
      lines: [line(2, 3, null, 14), line(6, 3, "Cold", 14)] },
    { id: 3, idPlace: null, orderType: "takeaway", closed: false, discount: null, createdAt: at(6), money: [], lines: [line(1, 1, null, 5)] },
  ];
  bills[1].money.push({ id: ++seq, type: "payment", method: "card", amount: 20000, idCurrency: 1, isChange: false, isReversal: false, createdAt: at(10) });
  const keys = new Map<string, number>();
  const reversed = new Set<number>();
  const listeners = new Set<() => void>();
  const changed = () => listeners.forEach((l) => l());
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const once = (key: string, make: () => number) => { const d = keys.get(key); if (d !== undefined) return d; const v = make(); keys.set(key, v); return v; };
  const findBill = (id: number) => { const b = bills.find((x) => x.id === id); if (!b) throw new DbError("NOT_FOUND"); return b; };
  const openBill = (id: number) => { const b = findBill(id); if (b.closed) throw new DbError("BILL_CLOSED"); return b; };
  const toBase = (amount: number, idCurrency: number) => (idCurrency === USD.id ? Math.round(amount * RATE / 100) : amount);
  const totals = (b: Bill) => {
    const total = b.lines.filter((l) => !l.removed).reduce((s, l) => s + l.price * l.quantity, 0);
    const off = !b.discount ? 0 : b.discount.type === "amount" ? b.discount.value : Math.round(total * b.discount.value / 100);
    const counts = (m: Bill["money"][number]) => !m.isReversal && !reversed.has(m.id);
    const paid = b.money.filter(counts).reduce((s, m) => s + (m.type === "payment" ? toBase(m.amount, m.idCurrency)
      : m.type === "refund" ? -toBase(m.amount, m.idCurrency) : m.type === "debt" || m.type === "write_off" ? m.amount : 0), 0);
    return { total, finalTotal: Math.max(0, total - off), paid };
  };
  const placeOf = (id: number | null) => places.find((p) => p.id === id) ?? null;
  const strip = (p: Place & { removed: boolean }): Place => ({ id: p.id, number: p.number, label: p.label, available: p.available });

  return {
    floor: () => wait(() => ({
      base: IQD, places: places.filter((p) => !p.removed).sort((a, b) => a.number - b.number).map(strip),
      bills: bills.filter((b) => !b.closed).map((b) => ({ id: b.id, idPlace: b.idPlace, orderType: b.orderType, createdAt: b.createdAt,
        finalTotal: totals(b).finalTotal, paid: totals(b).paid,
        // as trg_reservation_clear_bill_request: paid in full ends "wants bill"
        billRequestedAt: totals(b).finalTotal > 0 && totals(b).paid >= totals(b).finalTotal ? null : b.requestedAt ?? null })),
      bookings: [],
    })),
    requestBill: (id, requested) => wait(() => {
      const b = findBill(id);
      if (b.closed) throw new DbError("BILL_CLOSED");
      b.requestedAt = requested ? b.requestedAt ?? new Date(now()) : null;
    }),
    moveBill: (id, idPlace) => wait(() => {
      const b = findBill(id);
      if (b.closed) throw new DbError("BILL_CLOSED");
      if (b.idPlace === null) throw new DbError("ORDER_TYPE_NOT_ALLOWED");
      if (b.idPlace === idPlace) return;
      const p = placeOf(idPlace);
      if (!p) throw new DbError("NOT_FOUND");
      if (p.removed || !p.available) throw new DbError("PLACE_UNAVAILABLE");
      if (bills.some((x) => !x.closed && x.idPlace === idPlace)) throw new DbError("PLACE_TAKEN");
      b.idPlace = idPlace;
    }),
    addPlace: (key, number, label) => wait(() => once(key, () => {
      if (!Number.isInteger(number) || number <= 0 || (label ?? "").length > 10) throw new DbError("INVALID_VALUE");
      if (places.some((p) => !p.removed && p.number === number && (p.label ?? "").toLowerCase() === (label ?? "").toLowerCase()))
        throw new DbError("PLACE_NUMBER_TAKEN");
      const id = Math.max(0, ...places.map((p) => p.id)) + 1;
      places.push({ id, number, label, available: true, removed: false });
      changed();
      return id;
    })),
    updatePlace: (p, next) => wait(() => {
      const row = places.find((x) => x.id === p.id && !x.removed);
      if (!row) throw new DbError("NOT_FOUND");
      if (!Number.isInteger(next.number) || next.number <= 0) throw new DbError("INVALID_VALUE");
      if ((next.removed || !next.available) && bills.some((b) => !b.closed && b.idPlace === p.id)) throw new DbError("PLACE_TAKEN");
      if (places.some((x) => x.id !== p.id && !x.removed && x.number === next.number && (x.label ?? "") === (next.label ?? "")))
        throw new DbError("PLACE_NUMBER_TAKEN");
      Object.assign(row, { number: next.number, label: next.label, available: next.available, removed: next.removed });
      changed();
    }),
    openBill: (key, idPlace, type) => wait(() => once(key, () => {
      if (idPlace !== null) {
        const p = places.find((x) => x.id === idPlace);
        if (!p) throw new DbError("NOT_FOUND");
        if (p.removed || !p.available) throw new DbError("PLACE_UNAVAILABLE");
        const open = bills.find((b) => !b.closed && b.idPlace === idPlace);
        if (open) return open.id;   // two waiters opening table 5 land on one bill
      }
      const id = Math.max(0, ...bills.map((b) => b.id)) + 1;
      bills.push({ id, idPlace, orderType: idPlace === null ? "takeaway" : type, closed: false, discount: null, createdAt: new Date(now()), lines: [], money: [] });
      changed();
      return id;
    })),
    bill: (id) => wait((): BillDetail => {
      const b = findBill(id);
      const t = totals(b);
      const p = placeOf(b.idPlace);
      // the pretend dishes are all put on by the pretend waiter Sara
      return { id: b.id, place: p ? strip(p) : null, orderType: b.orderType, isClosed: b.closed, openedAt: b.createdAt,
        joinToken: `00000000-0000-4000-8000-${String(b.id).padStart(12, "0")}`,
        billRequestedAt: t.finalTotal > 0 && t.paid >= t.finalTotal ? null : b.requestedAt ?? null,
        waiter: b.lines.length ? { name: "Sara", isOwner: false } : null, ...t, discount: b.discount,
        lines: b.lines.filter((l) => !l.removed).map(({ removed: _r, ...l }) => ({ ...l })),
        money: b.money.map(({ idCurrency, ...m }) => ({ ...m, currency: idCurrency === USD.id ? USD : IQD, cancelled: reversed.has(m.id) })),
        currencies: [IQD, USD], base: IQD };
    }),
    send: (key, idBill, lines) => wait(() => { once(key, () => {
      const b = openBill(idBill);
      if (lines.length < 1 || lines.length > 1000) throw new DbError("INVALID_VALUE");
      for (const l of lines) {
        const p = PRODUCTS[l.idProduct];
        if (!p) throw new DbError("NOT_FOUND");
        if (!p.sellable) throw new DbError("PRODUCT_UNAVAILABLE");
        if (!(l.quantity > 0)) throw new DbError("NEGATIVE_VALUE");
      }
      for (const l of lines) b.lines.push(line(l.idProduct, l.quantity, l.note?.trim() || null, 0));
      changed();
      return 1;
    }); }),
    cancelLine: (idLine, _wasted) => wait(() => {
      const b = bills.find((x) => x.lines.some((l) => l.id === idLine));
      if (!b) throw new DbError("NOT_FOUND");
      const l = b.lines.find((x) => x.id === idLine)!;
      if (l.removed) throw new DbError("LINE_ALREADY_CANCELLED");
      if (b.closed) throw new DbError("BILL_CLOSED");
      l.removed = true;
      changed();
    }),
    setDiscount: (idBill, d) => wait(() => {
      const b = openBill(idBill);
      if (!(d.value > 0)) throw new DbError("NEGATIVE_VALUE");
      if (!Number.isInteger(d.value) || (d.type === "percent" && d.value > 100)) throw new DbError("INVALID_VALUE");   // value is bigint
      b.discount = { ...d };
      changed();
    }),
    removeDiscount: (idBill) => wait(() => {
      const b = openBill(idBill);
      if (!b.discount) throw new DbError("NOT_FOUND");
      b.discount = null;
      changed();
    }),
    pay: (key, idBill, p) => wait(() => { once(key, () => {
      const b = openBill(idBill);
      if (!(p.amount > 0) || p.change < 0) throw new DbError("NEGATIVE_VALUE");
      if (p.change > 0 && p.method !== "cash") throw new DbError("CHANGE_NEEDS_CASH");
      if (p.change >= p.amount) throw new DbError("INVALID_VALUE");
      b.money.push({ id: ++seq, type: "payment", method: p.method, amount: p.amount - p.change, idCurrency: p.idCurrency, isChange: false,
        isReversal: false, createdAt: new Date(now()) });
      changed();
      return 1;
    }); }),
    cancelMoney: (id, _note) => wait(() => {
      const b = bills.find((x) => x.money.some((m) => m.id === id));
      if (!b) throw new DbError("NOT_FOUND");
      const m = b.money.find((x) => x.id === id)!;
      if (m.isReversal) throw new DbError("ALREADY_A_REVERSAL");
      if (reversed.has(id)) throw new DbError("ALREADY_CANCELLED");
      if (b.closed) throw new DbError("BILL_CLOSED");
      reversed.add(id);
      b.money.push({ ...m, id: ++seq, isReversal: true, createdAt: new Date(now()) });
      changed();
    }),
    close: (key, idBill, s) => wait(() => { once(key, () => {
      const b = openBill(idBill);
      const left = Math.max(0, totals(b).finalTotal - totals(b).paid);
      if (s.way === "write_off" && !s.note.trim()) throw new DbError("NOTE_REQUIRED");
      if (s.way === "payment") {
        if (s.change > 0 && s.method !== "cash") throw new DbError("CHANGE_NEEDS_CASH");
        if (toBase(s.amount - s.change, s.idCurrency) < left) throw new DbError("BILL_UNPAID");
        b.money.push({ id: ++seq, type: "payment", method: s.method, amount: s.amount - s.change, idCurrency: s.idCurrency, isChange: false,
          isReversal: false, createdAt: new Date(now()) });
      }
      if (s.way === "debt" || s.way === "write_off") b.money.push({ id: ++seq, type: s.way, method: null, amount: left, idCurrency: IQD.id,
        isChange: false, isReversal: false, createdAt: new Date(now()) });
      if (s.way === "none" && left > 0) throw new DbError("BILL_UNPAID");
      b.closed = true;
      b.lines.forEach((l) => { l.isDone = true; });
      changed();
      return 1;
    }); }),
    kitchen: () => wait(() => bills.filter((b) => !b.closed).flatMap((b) => b.lines.filter((l) => !l.removed && !l.isDone)
      .map((l): KitchenLine => ({ id: l.id, idBill: b.id, placeNumber: placeOf(b.idPlace)?.number ?? null, orderType: b.orderType,
        name: l.name, quantity: l.quantity, note: l.note, createdAt: l.createdAt })))
      .sort((a, b) => a.createdAt.getTime() - b.createdAt.getTime())),
    setDone: (idLine, done) => wait(() => {
      const b = bills.find((x) => x.lines.some((l) => l.id === idLine && !l.removed));
      if (!b) throw new DbError("NOT_FOUND");
      if (b.closed) throw new DbError("BILL_CLOSED");
      b.lines.find((l) => l.id === idLine)!.isDone = done;
      changed();
    }),
    watch(onChange) { listeners.add(onChange); return () => { listeners.delete(onChange); }; },
  };
}
