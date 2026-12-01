// shared/services/settings.ts — what the Settings page needs from the database: the business's currencies (currency)
// with each one's rate to the base (exchange_rate), and the functions that change them (add_currency, update_currency,
// delete_currency, set_exchange_rate) and close the business for good (close_business), owner only; where the business is
// (business_location, set_business_location, cloud only), the owner's POS login (set_owner_pos_login) and the saved order
// notes (shortcut_order: add_shortcut_order, remove_shortcut_order; permission manage_menu).
import type { Currency } from "./bills.ts";

/** A currency the business accepts; `rate`: base major units for 1 of it (null for the base, or not set yet). */
export type SettingsCurrency = Currency & { isActive: boolean; rate: number | null };
export type RateDirection = "base_per_unit" | "units_per_base";

/** A city from the fixed list (CITY LIST RULE), its name in the four languages and its province. */
export type City = { id: number; name: { en: string; ar: string | null; syr: string | null; ku: string | null }; province: string | null };
/** Where the business is (BUSINESS DIRECTORY RULE): null until the owner sets it. `point`: the map point was set. */
export type BusinessLocation = { city: City; street: string; unit: string | null; directions: string | null; point: boolean };
export type LocationInput = { idCity: number; street: string; unit: string; directions: string; latitude: number | null; longitude: number | null };
/** A saved order note a waiter taps on a dish ("no onion"). */
export type SavedNote = { id: number; text: string };
/** The Business part of Settings: where it is, the owner's POS username (null until set), the saved notes. */
export type BusinessSettings = { location: BusinessLocation | null; posUsername: string | null; notes: SavedNote[] };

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
  /** Where the business is, the owner's POS username and the saved notes. A login that may not read the location (staff
   *  not the owner) gets it as null. */
  business(): Promise<BusinessSettings>;
  /** The saved order notes, for the Bill's dish window. */
  notes(): Promise<SavedNote[]>;
  /** Up to 20 cities whose name (any language) starts with or holds the text typed, the biggest first. */
  cities(text: string): Promise<City[]>;
  /** Owner only, on the cloud. Errors: NOT_FOUND (a city not on the list), INVALID_VALUE (a street; both parts of the map
   *  point or neither), LOCATION_TOO_FAR (the point more than 50 km from the city), BUSINESS_CLOSED. */
  setLocation(l: LocationInput): Promise<void>;
  /** Owner only: the owner's own POS username and password (null keeps the password). Errors: INVALID_VALUE, WEAK_PASSWORD,
   *  USERNAME_TAKEN. */
  setPosLogin(username: string, password: string | null): Promise<void>;
  /** Owner only, on the cloud address of a business working on its shop PC: a new shop PC password, which the PC takes
   *  the next time it reaches the cloud (OWNER PASSWORD FROM THE CLOUD RULE). Errors: REAUTH_NEEDED (log in with the email
   *  in the last 10 minutes), WEAK_PASSWORD, INVALID_VALUE (the business is on the cloud), NO_PERMISSION. */
  resetPosPassword(password: string): Promise<void>;
  /** Errors: NO_PERMISSION (manage_menu), INVALID_VALUE (1–100 characters). A note already saved is kept once. */
  addNote(text: string): Promise<void>;
  /** Errors: NO_PERMISSION, NOT_FOUND (removed on another device). */
  removeNote(id: number): Promise<void>;
  /** Closes the business for good. Errors: REAUTH_NEEDED (log in with the email in the last 10 minutes), NO_PERMISSION. */
  closeBusiness(): Promise<void>;
}
