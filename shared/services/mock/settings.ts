// shared/services/mock/settings.ts — pretend currencies and rates, so the Settings page can be built and tested with no
// database (CLAUDE.md section 5). It answers like the database functions: a 3-letter code, a symbol, 0–4 decimals, not
// twice (INVALID_VALUE); the base never deleted (BASE_CURRENCY_DELETE) nor turned off (INVALID_VALUE); a currency money
// uses never deleted (CURRENCY_IN_USE) nor its code changed (CURRENCY_LOCKED); closing needs a fresh email login.
import { DbError } from "../errors.ts";
import { currencyPage, type BusinessLocation, type City, type SavedNote, type SettingsCurrency, type SettingsDb } from "../settings.ts";

export function mockSettings({ delayMs = 300 }: { delayMs?: number } = {}): SettingsDb {
  const cur: (SettingsCurrency & { used: boolean })[] = [
    { id: 1, code: "IQD", symbol: "د.ع", decimals: 0, isBase: true, isActive: true, rate: null, used: true },
    { id: 2, code: "USD", symbol: "$", decimals: 2, isBase: false, isActive: true, rate: 1310, used: true },
  ];
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) =>
    setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const valid = (code: string, symbol: string, decimals: number) =>
    /^[A-Z]{3}$/.test(code.trim().toUpperCase()) && symbol.trim().length >= 1 && symbol.trim().length <= 10 && Number.isInteger(decimals) && decimals >= 0 && decimals <= 4;
  const find = (id: number) => { const c = cur.find((x) => x.id === id); if (!c) throw new DbError("NOT_FOUND"); return c; };
  const CITIES: City[] = [{ id: 1, name: { en: "Erbil", ar: "أربيل", syr: null, ku: "هەولێر" }, province: "Erbil" },
    { id: 2, name: { en: "Baghdad", ar: "بغداد", syr: null, ku: null }, province: "Baghdad" }];
  let location: BusinessLocation | null = null;
  let posUsername: string | null = null;
  const notes: SavedNote[] = [{ id: 1, text: "No onion" }];
  let seqNote = 1;
  return {
    currencies: () => wait(() => cur.map(({ used: _u, ...c }) => ({ ...c }))),
    business: () => wait(() => ({ location: location && { ...location }, posUsername, notes: notes.map((n) => ({ ...n })) })),
    notes: () => wait(() => notes.map((n) => ({ ...n }))),
    cities: (text) => wait(() => CITIES.filter((c) => text.trim() && c.name.en.toLowerCase().includes(text.trim().toLowerCase()))),
    setLocation: (l) => wait(() => {
      const c = CITIES.find((x) => x.id === l.idCity);
      if (!c) throw new DbError("NOT_FOUND");
      if (!l.street.trim() || (l.latitude === null) !== (l.longitude === null)) throw new DbError("INVALID_VALUE");
      location = { city: c, street: l.street.trim(), unit: l.unit.trim() || null, directions: l.directions.trim() || null, point: l.latitude !== null };
    }),
    setPosLogin: (username, password) => wait(() => {
      if (!/^[a-z0-9._-]{3,40}$/.test(username.trim().toLowerCase())) throw new DbError("INVALID_VALUE");
      if (posUsername === null && !password) throw new DbError("WEAK_PASSWORD");
      posUsername = username.trim().toLowerCase();
    }),
    resetPosPassword: (password) => wait(() => {
      if (posUsername === null) throw new DbError("INVALID_VALUE");
      if (password.length < 8) throw new DbError("WEAK_PASSWORD");
    }),
    addNote: (text) => wait(() => {
      const t = text.trim();
      if (t.length < 1 || t.length > 100) throw new DbError("INVALID_VALUE");
      if (!notes.some((n) => n.text === t)) notes.push({ id: ++seqNote, text: t });
    }),
    removeNote: (id) => wait(() => { const i = notes.findIndex((n) => n.id === id); if (i < 0) throw new DbError("NOT_FOUND"); notes.splice(i, 1); }),
    page: (q) => wait(() => currencyPage(cur.map(({ used: _u, ...c }) => ({ ...c })), q)),
    addCurrency: (code, symbol, decimals) => wait(() => {
      if (!valid(code, symbol, decimals) || cur.some((c) => c.code === code.trim().toUpperCase())) throw new DbError("INVALID_VALUE");
      cur.push({ id: Math.max(...cur.map((c) => c.id)) + 1, code: code.trim().toUpperCase(), symbol: symbol.trim(), decimals, isBase: false, isActive: true,
        rate: null, used: false });
    }),
    updateCurrency: (c, n) => wait(() => {
      const row = find(c.id);
      if (!valid(n.code, n.symbol, n.decimals) || (row.isBase && !n.isActive)) throw new DbError("INVALID_VALUE");
      if (row.used && (n.code.trim().toUpperCase() !== row.code || n.decimals !== row.decimals)) throw new DbError("CURRENCY_LOCKED");
      Object.assign(row, { code: n.code.trim().toUpperCase(), symbol: n.symbol.trim(), decimals: n.decimals, isActive: n.isActive });
    }),
    deleteCurrency: (c) => wait(() => {
      const row = find(c.id);
      if (row.isBase) throw new DbError("BASE_CURRENCY_DELETE");
      if (row.used) throw new DbError("CURRENCY_IN_USE");
      cur.splice(cur.indexOf(row), 1);
    }),
    setRate: (idCurrency, rate, direction) => wait(() => {
      const row = find(idCurrency);
      if (row.isBase || !(rate > 0) || !["base_per_unit", "units_per_base"].includes(direction)) throw new DbError("INVALID_VALUE");
      row.rate = direction === "base_per_unit" ? rate : Math.round((1 / rate) * 1e15) / 1e15;
    }),
    // the pretend login is a POS login, never a fresh email login: closing is always refused here
    closeBusiness: () => wait(() => { throw new DbError("REAUTH_NEEDED"); }),
  };
}
