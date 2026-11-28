// shared/services/settings.ts — what the Settings page needs from the database: the business's currencies (currency)
// with each one's rate to the base (exchange_rate), and the functions that change them (add_currency, update_currency,
// delete_currency, set_exchange_rate) and close the business for good (close_business). Owner only, all of them.
import type { Currency } from "./bills.ts";

/** A currency the business accepts; `rate`: base major units for 1 of it (null for the base, or not set yet). */
export type SettingsCurrency = Currency & { isActive: boolean; rate: number | null };
export type RateDirection = "base_per_unit" | "units_per_base";

/** The currency table: the column sorted by and the rows already shown. */
export type CurrencySort = "code" | "symbol" | "decimals" | "rate";
export type CurrencyQuery = { sort: CurrencySort; descending: boolean; offset: number };
export type CurrencyPage = { rows: SettingsCurrency[]; total: number };

/** The page list_currencies answers, from every currency: for the pretend service and its tests. */
export function currencyPage(all: SettingsCurrency[], q: CurrencyQuery): CurrencyPage {
  const key = (c: SettingsCurrency): string | number | null => ({ code: c.code, symbol: c.symbol, decimals: c.decimals, rate: c.rate })[q.sort];
  const sorted = [...all].sort((a, b) => {
    const ka = key(a), kb = key(b);
    if (ka === null || kb === null) return ka === kb ? a.id - b.id : ka === null ? 1 : -1;
    const c = typeof ka === "number" ? ka - (kb as number) : String(ka).localeCompare(String(kb));
    return c !== 0 ? (q.descending ? -c : c) : a.id - b.id;
  });
  return { rows: sorted.slice(q.offset, q.offset + 50), total: all.length };
}

export interface SettingsDb {
  currencies(): Promise<SettingsCurrency[]>;
  /** One page of the currency table, sorted and counted by the database (list_currencies, TABLE READ RULE). */
  page(q: CurrencyQuery): Promise<CurrencyPage>;
  /** Errors: INVALID_VALUE (a 3-letter code, a symbol, 0–4 decimals, not already one). */
  addCurrency(code: string, symbol: string, decimals: number): Promise<void>;
  /** Errors: CURRENCY_LOCKED (code or decimals once money uses it), INVALID_VALUE (the base stays on), NOT_FOUND. */
  updateCurrency(c: SettingsCurrency, next: { code: string; symbol: string; decimals: number; isActive: boolean }): Promise<void>;
  /** Errors: BASE_CURRENCY_DELETE, CURRENCY_IN_USE, NOT_FOUND. */
  deleteCurrency(c: SettingsCurrency): Promise<void>;
  /** The number as the owner reads it: "1 USD = 1,310 IQD" is 1310 with base_per_unit (base IQD). Errors: INVALID_VALUE. */
  setRate(idCurrency: number, rate: number, direction: RateDirection): Promise<void>;
  /** Closes the business for good. Errors: REAUTH_NEEDED (log in with the email in the last 10 minutes), NO_PERMISSION. */
  closeBusiness(): Promise<void>;
}
