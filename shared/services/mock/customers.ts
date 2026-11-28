// shared/services/mock/customers.ts — pretend customers with debts, answering like the database functions: a phone
// already used finds that customer, someone who owes cannot be removed (CUSTOMER_HAS_DEBT), a payment or write-off never
// above what the bill owes (DEBT_OVERPAY), a write-off needs a note (NOTE_REQUIRED), a payment in dollars counted in
// dinars at the pretend rate.
import { customerPage } from "../customers.ts";
import { DbError } from "../errors.ts";
import type { Customer, CustomersDb } from "../customers.ts";
import type { Currency } from "../bills.ts";

const IQD: Currency = { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true };
const USD: Currency = { id: 2, code: "USD", symbol: "$", decimals: 2, isBase: false };
const RATE = 1310;   // 1 USD = 1,310 IQD (the same pretend rate as mock/bills.ts); a dollar cent is 13.1 dinars

export function mockCustomers({ delayMs = 300 }: { delayMs?: number } = {}): CustomersDb {
  const people: (Customer & { removed: boolean })[] = [
    { id: 1, name: "Ahmed Saleh", phone: "07501112233", note: "Pays every Thursday", debt: 0, isActive: true, removed: false },
    { id: 2, name: "Huda Aziz", phone: "07709998877", note: null, debt: 0, isActive: true, removed: false },
  ];
  const debts = [{ idCustomer: 1, idBill: 41, owed: 32000, since: new Date(Date.now() - 3 * 86_400_000) },
    { idCustomer: 1, idBill: 57, owed: 8500, since: new Date(Date.now() - 86_400_000) }];
  const keys = new Set<string>();
  const sync = () => people.forEach((p) => { p.debt = debts.filter((d) => d.idCustomer === p.id).reduce((s, d) => s + d.owed, 0); });
  sync();
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const find = (id: number) => { const p = people.find((x) => x.id === id && !x.removed); if (!p) throw new DbError("NOT_FOUND"); return p; };
  const settle = (key: string, idCustomer: number, idBill: number, amount: number) => {
    if (keys.has(key)) return;
    find(idCustomer);
    const d = debts.find((x) => x.idCustomer === idCustomer && x.idBill === idBill);
    if (!d) throw new DbError("NOT_FOUND");
    if (!(amount > 0)) throw new DbError("NEGATIVE_VALUE");
    if (amount > d.owed) throw new DbError("DEBT_OVERPAY");
    d.owed -= amount;
    keys.add(key);
    sync();
  };
  return {
    currencies: () => wait(() => [IQD, USD]),
    list: () => wait(() => people.filter((p) => !p.removed).map(({ removed: _r, ...p }) => ({ ...p })).sort((a, b) => Number(b.debt > 0) - Number(a.debt > 0))),
    page: (q) => wait(() => customerPage(people.filter((p) => !p.removed).map(({ removed: _r, ...p }) => ({ ...p })), q)),
    findOrAdd: (name, phone) => wait(() => {
      if (!name.trim() || name.length > 200) throw new DbError("INVALID_VALUE");
      const same = phone ? people.find((p) => !p.removed && p.phone === phone) : undefined;
      if (same) return same.id;
      const id = Math.max(0, ...people.map((p) => p.id)) + 1;
      people.push({ id, name: name.trim(), phone, note: null, debt: 0, isActive: true, removed: false });
      return id;
    }),
    update: (c, n) => wait(() => {
      const p = find(c.id);
      if (!n.name.trim()) throw new DbError("INVALID_VALUE");
      if (n.removed && p.debt > 0) throw new DbError("CUSTOMER_HAS_DEBT");
      if (n.phone && people.some((x) => x.id !== c.id && !x.removed && x.phone === n.phone)) throw new DbError("INVALID_VALUE");
      Object.assign(p, { name: n.name.trim(), phone: n.phone, note: n.note, isActive: n.isActive, removed: n.removed });
    }),
    debts: (idCustomer) => wait(() => debts.filter((d) => d.idCustomer === idCustomer && d.owed > 0).map(({ idBill, owed, since }) => ({ idBill, owed, since }))),
    // paid in dollars: counted in dinars at the owner's rate, as record_debt_payment does
    payDebt: (key, idCustomer, idBill, amount, idCurrency) => wait(() =>
      settle(key, idCustomer, idBill, idCurrency === USD.id ? Math.round(amount * RATE / 100) : amount)),
    writeOff: (key, idCustomer, idBill, amount, note) => wait(() => {
      if (!note.trim()) throw new DbError("NOTE_REQUIRED");
      settle(key, idCustomer, idBill, amount);
    }),
  };
}
