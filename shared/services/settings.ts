// shared/services/settings.ts — what the Settings page needs from the database: the business's currencies (currency)
// with each one's rate to the base (exchange_rate), and the functions that change them (add_currency, update_currency,
// delete_currency, set_exchange_rate) and close the business for good (close_business). Owner only, all of them.
import type { Currency } from "./bills.ts";

/** A currency the business accepts; `rate`: base major units for 1 of it (null for the base, or not set yet). */
export type SettingsCurrency = Currency & { isActive: boolean; rate: number | null };
export type RateDirection = "base_per_unit" | "units_per_base";

export interface SettingsDb {
  currencies(): Promise<SettingsCurrency[]>;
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
