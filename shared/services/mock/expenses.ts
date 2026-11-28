// shared/services/mock/expenses.ts — pretend expenses and a pretend drawer, so the Expenses page can be built and tested
// with no database (CLAUDE.md section 5). It answers like the database functions: a kind's name 1–200 characters and
// not used by another (INVALID_VALUE), a receiver needed (INVALID_VALUE), cash never taken below 0 (INSUFFICIENT_FUNDS)
// nor tips handed out beyond the tips (TIPS_EXCEEDED), a cancel only once (ALREADY_CANCELLED), a request key counts once.
import { DbError } from "../errors.ts";
import type { Currency } from "../bills.ts";
import { expensePage, type CashMove, type Expense, type ExpenseType, type ExpensesDb } from "../expenses.ts";

const IQD: Currency = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };
const USD: Currency = { id: 2, code: "USD", symbol: "$", decimals: 2, isBase: false };
const CUR = [IQD, USD];

export function mockExpenses({ delayMs = 300, now = () => Date.now() }: { delayMs?: number; now?: () => number } = {}): ExpensesDb {
  const types: (ExpenseType & { removed: boolean })[] = [
    { id: 1, name: "Rent", removed: false }, { id: 2, name: "Electricity", removed: false }, { id: 3, name: "Repairs", removed: false }];
  let seq = 700;
  const day = (n: number) => new Date(now() - n * 86_400_000);
  const expenses: Expense[] = [
    { id: ++seq, idType: 2, amount: 85000, currency: IQD, method: "cash", recipient: "Generator owner", note: "November", cancelled: false, createdAt: day(1) },
    { id: ++seq, idType: 3, amount: 25000, currency: IQD, method: "cash", recipient: "Plumber", note: null, cancelled: false, createdAt: day(3) },
  ];
  const moves: CashMove[] = [{ id: ++seq, amount: 200000, currency: IQD, isTipPayout: false, note: "Opening float", cancelled: false, createdAt: day(4) }];
  const drawer = new Map<number, { balance: number; tips: number }>([[1, { balance: 340000, tips: 18000 }], [2, { balance: 5000, tips: 0 }]]);
  const keys = new Set<string>();
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const once = (key: string, act: () => void) => { if (keys.has(key)) return; act(); keys.add(key); };
  const cur = (id: number) => { const c = CUR.find((x) => x.id === id); if (!c) throw new DbError("NOT_FOUND"); return c; };
  // cash moves change the drawer; never below 0, and tips handed out never beyond the tips
  const cash = (idCurrency: number, delta: number, tipDelta = 0) => {
    const d = drawer.get(idCurrency) ?? { balance: 0, tips: 0 };
    if (d.balance + delta < 0) throw new DbError("INSUFFICIENT_FUNDS");
    if (d.tips + tipDelta < 0) throw new DbError("TIPS_EXCEEDED");
    drawer.set(idCurrency, { balance: d.balance + delta, tips: d.tips + tipDelta });
  };
  const nameOk = (name: string, except: number | null) => {
    const n = name.trim();
    return n.length >= 1 && n.length <= 200 && !types.some((t) => !t.removed && t.id !== except && t.name.toLowerCase() === n.toLowerCase());
  };

  return {
    load: () => wait(() => ({ base: IQD, currencies: CUR, types: types.filter((t) => !t.removed).map(({ removed: _r, ...t }) => t),
      drawer: CUR.map((c) => ({ currency: c, ...(drawer.get(c.id) ?? { balance: 0, tips: 0 }) })),
      moves: [...moves].sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime()).map((m) => ({ ...m })) })),
    page: (q) => wait(() => {
      const d = new Date(now());
      return expensePage(expenses.map((e) => ({ ...e, kind: types.find((x) => x.id === e.idType)?.name ?? "" })), q, new Date(d.getFullYear(), d.getMonth(), 1));
    }),
    addType: (key, name) => wait(() => {
      let id = 0;
      once(key, () => { if (!nameOk(name, null)) throw new DbError("INVALID_VALUE"); id = ++seq; types.push({ id, name: name.trim(), removed: false }); });
      return id || types.find((t) => t.name === name.trim())!.id;
    }),
    updateType: (t, name, removed) => wait(() => {
      const row = types.find((x) => x.id === t.id && !x.removed);
      if (!row) throw new DbError("NOT_FOUND");
      if (!nameOk(name, t.id)) throw new DbError("INVALID_VALUE");
      Object.assign(row, { name: name.trim(), removed });
    }),
    addExpense: (key, e) => wait(() => once(key, () => {
      if (!types.some((t) => t.id === e.idType && !t.removed)) throw new DbError("NOT_FOUND");
      if (!(e.amount > 0)) throw new DbError("NEGATIVE_VALUE");
      if (!e.recipient.trim()) throw new DbError("INVALID_VALUE");
      const c = cur(e.idCurrency);
      if (e.method === "cash") cash(c.id, -e.amount);
      expenses.push({ id: ++seq, idType: e.idType, amount: e.amount, currency: c, method: e.method, recipient: e.recipient.trim(),
        note: e.note?.trim() || null, cancelled: false, createdAt: new Date(now()) });
    })),
    cancelExpense: (id) => wait(() => {
      const e = expenses.find((x) => x.id === id);
      if (!e) throw new DbError("NOT_FOUND");
      if (e.cancelled) throw new DbError("ALREADY_CANCELLED");
      if (e.method === "cash") cash(e.currency.id, e.amount);
      e.cancelled = true;
    }),
    moveCash: (key, amount, idCurrency, isTipPayout, note) => wait(() => once(key, () => {
      if (amount === 0 || !Number.isInteger(amount) || (isTipPayout && amount > 0)) throw new DbError("INVALID_VALUE");
      const c = cur(idCurrency);
      cash(c.id, amount, isTipPayout ? amount : 0);
      moves.push({ id: ++seq, amount, currency: c, isTipPayout, note: note?.trim() || null, cancelled: false, createdAt: new Date(now()) });
    })),
    cancelCash: (id) => wait(() => {
      const m = moves.find((x) => x.id === id);
      if (!m) throw new DbError("NOT_FOUND");
      if (m.cancelled) throw new DbError("ALREADY_CANCELLED");
      cash(m.currency.id, -m.amount, m.isTipPayout ? -m.amount : 0);
      m.cancelled = true;
    }),
  };
}
