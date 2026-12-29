// shared/services/settings.ts — what the Settings page needs from the database: the business's currencies (currency)
// with each one's rate to the base (exchange_rate), and the functions that change them (add_currency, update_currency,
// delete_currency, set_exchange_rate) and close the business for good (close_business), owner only; where the business is
// (business_location, set_business_location, cloud only), whether search engines may show it (business_search_listing,
// set_search_listing, cloud only), the business's own online payment account (business_payment_gateway, through the
// payment-gateway cloud function: ONLINE PAYMENT GATEWAY RULE, cloud only), the owner's POS login (set_owner_pos_login) and the saved order
// notes (shortcut_order: add_shortcut_order, remove_shortcut_order; permission manage_menu).
import type { Currency } from "./bills.ts";

/** A currency the business accepts; `rate`: base major units for 1 of it (null for the base, or not set yet). */
export type SettingsCurrency = Currency & { isActive: boolean; rate: number | null };
export type RateDirection = "base_per_unit" | "units_per_base";

/** A city from the fixed list (CITY LIST RULE), its name in the four languages and its province. */
export type City = { id: number; name: { en: string; ar: string | null; syr: string | null; ku: string | null }; province: string | null };
/** Where the business is (BUSINESS DIRECTORY RULE): null until the owner sets it. `point`: the map point was set, with its
 *  coordinates kept so editing street/unit preserves the saved map pin instead of wiping it to null. */
export type BusinessLocation = { city: City; street: string; unit: string | null; directions: string | null; point: boolean;
  latitude: number | null; longitude: number | null };
export type LocationInput = { idCity: number; street: string; unit: string; directions: string; latitude: number | null; longitude: number | null };
/** A saved order note a waiter taps on a dish ("no onion"). */
export type SavedNote = { id: number; text: string };
/** The Business part of Settings: where it is, the owner's POS username (null until set), the saved notes, and whether
 *  search engines may show the place (SEARCH LISTING RULE): null where it cannot be read, the shop PC of a hybrid business,
 *  whose database does not hold it (it lives on the cloud). */
export type BusinessSettings = { location: BusinessLocation | null; posUsername: string | null; notes: SavedNote[]; inSearch: boolean | null;
  /** The business's own online payment accounts (ONLINE PAYMENT GATEWAY RULE): null where they cannot be read (the shop PC,
   *  whose database does not hold them; a login that is not the owner). */
  payments: PaymentGateway[] | null;
  /** Whether this cloud takes test payments (testPaymentsAllowed): the window shows Test or Live only then. */
  testPayments: boolean;
  /** The owner's login email (business.email), shown to the owner only, so one who logs in with the POS username forgets
   *  it never (owner, 2026-12-20); null when it cannot be read. */
  ownerEmail: string | null };
/** A business's own payment account with a provider: what is not secret, and only the secret's last 4 characters.
 *  `testMode`: the provider's test server (no real money). `checkedAt` / `checkPassed`: the provider's last answer. */
/** The three providers (0299): ZainCash, FastPay, Qi Card. */
export type PaymentProvider = "zaincash" | "fastpay" | "qicard";
/** Their names: brand names, never translated (Settings). */
export const PAY_NAMES: Record<PaymentProvider, string> = { zaincash: "ZainCash", fastpay: "FastPay", qicard: "Qi Card" };
/** `settings`: what is not secret, its keys per provider: ZainCash {client_id}, FastPay {store_id}, Qi Card {terminal_id, username}. */
export type PaymentGateway = { provider: PaymentProvider; settings: Record<string, string>; secretLast4: string; testMode: boolean; enabled: boolean;
  checkedAt: Date | null; checkPassed: boolean };
export type PaymentGatewayInput = { provider: PaymentProvider; testMode: boolean; settings: Record<string, string>; secret: string | null };

/** The development project (scripts/release: DEV_REF). */
export const DEV_PROJECT = "ujnhhywkyiucczmmgtto";
/** Whether a cloud takes test payments (a provider's test server, no real money): the development project and this computer
 *  only, never production (owner, 2026-12-13), told by the cloud's address. The payment-gateway cloud function holds the same
 *  rule (cloud/functions/payment-gateway/gateway.ts, which no app may import) and refuses a test account anywhere else
 *  (TEST_PAYMENTS_OFF). Why: on production a Qi Card account left on its test server let a customer pay with Qi Card's
 *  published test card, and the bill closed with no money taken. */
export function testPaymentsAllowed(cloudUrl: string | undefined): boolean {
  let host: string;
  try { host = new URL(cloudUrl ?? "").hostname; } catch { return false; }
  return host === `${DEV_PROJECT}.supabase.co` || host === "localhost" || host === "127.0.0.1" || host === "[::1]";
}

/** The currency table: the column sorted by and the rows already shown. */
export type CurrencySort = "code" | "symbol" | "rate";
export type CurrencyQuery = { sort: CurrencySort; descending: boolean; offset: number };
export type CurrencyPage = { rows: SettingsCurrency[]; total: number };

export interface SettingsDb {
  /** One page of the currency table, sorted and counted by the database (list_currencies, TABLE READ RULE). */
  page(q: CurrencyQuery): Promise<CurrencyPage>;
  /** Errors: INVALID_VALUE (a 3-letter code, a symbol, not already one). */
  addCurrency(code: string, symbol: string): Promise<void>;
  /** Errors: CURRENCY_LOCKED (the code once money uses it), INVALID_VALUE (the base stays on), CURRENCY_HAS_MONEY (turned off
   *  while cash, tips or a supplier debt is left in it, 0250), NOT_FOUND. */
  updateCurrency(c: SettingsCurrency, next: { code: string; symbol: string; isActive: boolean }): Promise<void>;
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
  /** Owner only, on the cloud: search engines may show the place (true), or are told to leave it out (false). Errors:
   *  NO_PERMISSION, BUSINESS_CLOSED. */
  setSearchListing(on: boolean): Promise<void>;
  /** Owner only, on the cloud: the business's account with one provider, checked with that provider before it is saved
   *  (`secret` null keeps the saved one). Errors: EMAIL_LOGIN_NEEDED (the owner's POS login: only the email login may, at any time; 0310), GATEWAY_REFUSED
   *  (the provider said no to these logins: nothing saved), GATEWAY_UNREACHABLE, GATEWAY_LIVE_UNAVAILABLE (the live server is not set up yet),
   *  TEST_PAYMENTS_OFF (a test account where only live ones are taken: production),
   *  SECRET_REQUIRED, INVALID_VALUE, BUSINESS_CLOSED, PAYMENTS_UNAVAILABLE. Another account may be saved at any time: each
   *  customer's payment keeps the account it is paid into (0370). */
  savePaymentGateway(input: PaymentGatewayInput): Promise<void>;
  /** Owner only, on the cloud: checks one provider's saved logins again; a refusal switches that way of paying off. Errors as
   *  savePaymentGateway, and NOT_FOUND (nothing saved). */
  testPaymentGateway(provider: PaymentProvider): Promise<{ passed: boolean }>;
  /** Owner only, on the cloud: customers may pay with this provider, or not. Errors: GATEWAY_NOT_TESTED (the provider refused
   *  the logins at their last check), NOT_FOUND, NO_PERMISSION, BUSINESS_CLOSED. */
  setPaymentGatewayEnabled(provider: PaymentProvider, on: boolean): Promise<void>;
  /** Owner only: the owner's own POS username and password (null keeps the password). Errors: INVALID_VALUE, WEAK_PASSWORD,
   *  USERNAME_TAKEN. */
  setPosLogin(username: string, password: string | null): Promise<void>;
  /** Owner only, on the cloud address of a business working on its shop PC: a new shop PC password, which the PC takes
   *  the next time it reaches the cloud (OWNER PASSWORD FROM THE CLOUD RULE). Errors: EMAIL_LOGIN_NEEDED (the owner's POS
   *  login: only the email login may, at any time; 0313), WEAK_PASSWORD, INVALID_VALUE (the business is on the cloud), NO_PERMISSION. */
  resetPosPassword(password: string): Promise<void>;
  /** Errors: NO_PERMISSION (manage_menu), INVALID_VALUE (1–100 characters). A note already saved is kept once. */
  addNote(text: string): Promise<void>;
  /** Errors: NO_PERMISSION, NOT_FOUND (removed on another device). */
  removeNote(id: number): Promise<void>;
  /** Closes the business for good. Errors: EMAIL_LOGIN_NEEDED (only the owner's email login, at any time; 0313), NO_PERMISSION. */
  closeBusiness(): Promise<void>;
}
