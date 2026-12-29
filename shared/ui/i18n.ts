// shared/ui/i18n.ts — the four languages, their direction, the one translate function, and how numbers, money and
// dates are written (CLAUDE.md section 6: no hardcoded text, words that differ by business type; ui-instructions.txt
// section 4). Each page keeps its own words in its i18n/ folder (en.json, ar.json, syr.json, ku.json); shared words
// live in shared/ui/i18n/. Every language file has the same keys (i18n-check.test.ts).

/** The app's languages. Arabic is the default. Arabic, Syriac and Kurdish Sorani are written right to left. */
export const LANGUAGES = {
  ar: { dir: "rtl", name: "العربية" },
  en: { dir: "ltr", name: "English" },
  syr: { dir: "rtl", name: "ܣܘܪܝܝܐ" },
  ku: { dir: "rtl", name: "کوردی" },
} as const;

export type Language = keyof typeof LANGUAGES;
export const DEFAULT_LANGUAGE: Language = "ar";

/** The device's own language codes (their first part) that name one of ours. Kurdish Sorani is "ckb" on most phones; plain
 *  "ku" is taken as ours too. */
export const DEVICE_LANGUAGES: Record<string, Language> = { ar: "ar", en: "en", ckb: "ku", ku: "ku", syr: "syr" };

/** The language a person sees before they ever chose one (owner, 2026-12-12): the first of the device's languages
 *  (navigator.languages, in the order the person set them) that the app has, else Arabic. Never remembered: once they
 *  choose, their choice wins on this device and on their account. Why the device and not the country of the internet
 *  address: the language a person set on their phone is the one they read, while a country says little (an Arabic speaker
 *  in Toronto, an English-speaking visitor in Erbil); and two of the three apps are plain files with no server to ask.
 *  Example: an owner in Erbil whose phone is in Kurdish opens restaurant.fasolya.com for the first time and reads Kurdish. */
export function deviceLanguage(tags: readonly string[] | undefined): Language {
  for (const tag of tags ?? []) {
    const ours = DEVICE_LANGUAGES[tag.toLowerCase().split(/[-_]/)[0]];
    if (ours) return ours;
  }
  return DEFAULT_LANGUAGE;
}

/** One language's words: key → text. A text may hold {name} placeholders. */
export type Dictionary = Record<string, string>;

/** The locale each language formats numbers, money and dates with. Every language writes Western digits (0-9), the
 *  digits of prices, receipts and phone numbers in the shops (owner's decision, 2026-11-26; one line per language).
 *  Kurdish Sorani is ckb; Syriac has no locale of its own in browsers, so it formats like Arabic (Iraq). */
const LOCALE: Record<Language, string> = { ar: "ar-IQ-u-nu-latn", en: "en-IQ", syr: "ar-IQ-u-nu-latn", ku: "ckb-IQ-u-nu-latn" };

const DATE_LOCALE_CACHE = new Map<Language, string>();

/** The Intl locale used for dates and weekdays: uses the language's own locale when supported by the runtime (e.g.
 *  ckb-IQ-u-nu-latn for Kurdish Sorani), falling back to ar-IQ-u-nu-latn when a browser ships without ckb/syr date
 *  names (Chromium small-ICU otherwise falls back to English "Sun, Dec 13" inside Kurdish/Syriac RTL screens). */
export function dateLocale(language: Language): string {
  const hit = DATE_LOCALE_CACHE.get(language);
  if (hit) return hit;
  const want = LOCALE[language];
  const base = want.split("-")[0];
  const resolved = new Intl.DateTimeFormat(want).resolvedOptions().locale.toLowerCase();
  const chosen = resolved.startsWith(base) ? want : "ar-IQ-u-nu-latn";
  DATE_LOCALE_CACHE.set(language, chosen);
  return chosen;
}

/** Makes the t() function for one language and one business type.
 *  A word that differs by type is looked up as "<key>.<type>" first (place.restaurant = "Table", place.hotel =
 *  "Room"), then as "<key>". On a shop PC's address (`shopPc`) a word that says otherwise there is looked up as
 *  "<key>.shop_pc" before both. Why: there "no answer" means the shop PC, not the internet. Example: the PC restarts for an
 *  update; "No internet connection" sent the waiter to the router, while the Wi-Fi was fine.
 *  A counted text (given `language`) takes the form its count needs: "<key>.zero/one/two/few/many" when the language's
 *  plural rules pick that form and the key has it, else "<key>" itself, which is the "other" form (PLURAL RULE,
 *  ui-instructions.txt section 4; plural-check.test.ts).
 *  A missing key shows the key itself, never an empty space, and is reported in development; i18n-check.test.ts makes
 *  sure none is missing. */
export function createTranslator(dictionary: Dictionary, businessType?: string,
                                 onMissing: (key: string) => void = () => {}, shopPc = false, language?: Language) {
  return function t(key: string, vars?: Record<string, string | number>): string {
    const count = language && vars ? countOf(vars) : undefined;
    const form = count === undefined ? undefined : pluralForm(count, language!);
    const text = (form && form !== "other" ? dictionary[`${key}.${form}`] : undefined)
      ?? (shopPc ? dictionary[`${key}.shop_pc`] : undefined)
      ?? (businessType !== undefined ? dictionary[`${key}.${businessType}`] : undefined) ?? dictionary[key];
    if (text === undefined) { onMissing(key); return key; }
    return vars ? text.replace(/\{(\w+)\}/g, (all, name: string) => (name in vars ? String(vars[name]) : all)) : text;
  };
}

/** The plural rules each language counts with. Syriac has CLDR rules of its own (one, other); Kurdish Sorani is ckb. */
const PLURAL_LOCALE: Record<Language, string> = { ar: "ar", en: "en", syr: "syr", ku: "ckb" };

/** The forms a counted text may have besides its plain key, which is the "other" form. */
export const PLURAL_FORMS = ["zero", "one", "two", "few", "many"] as const;

/** Which form a count takes in a language: Arabic 0 zero, 1 one, 2 two, 3-10 few, 11-99 many, 100 other; English 1 one.
 *  Why: Arabic needs the singular after 1, the dual for 2, the plural for 3-10 and the singular again from 11; one fixed
 *  plural noun read "1 حجوزات" (owner's default language, on every list's count). */
export function pluralForm(count: number, language: Language): string {
  return new Intl.PluralRules(PLURAL_LOCALE[language]).select(count);
}

/** The count a text agrees with: the last number written in {n}, else in {total}. The noun follows the number just
 *  before it, so "50 of 312" (a table's count, loadedOf) agrees with 312, and "{done} of {total} photos" with total.
 *  Values come formatted ("1,845"); every language writes Western digits (LOCALE). */
function countOf(vars: Record<string, string | number>): number | undefined {
  const value = vars.n ?? vars.total;
  const numbers = value === undefined ? null : String(value).match(/\d[\d,]*(?:\.\d+)?/g);
  return numbers ? Number(numbers[numbers.length - 1].replace(/,/g, "")) : undefined;
}

/** Puts the language on the page: <html lang dir>. The whole layout mirrors at once through CSS logical properties
 *  (margin-inline-start, never margin-left), with no reload. */
export function applyLanguage(root: { lang: string; dir: string }, language: Language): void {
  root.lang = language;
  root.dir = LANGUAGES[language].dir;
}

/** Wraps text whose direction may differ from the page (a product name, a phone, a price) so it never jumbles the
 *  sentence around it: Unicode "first strong isolate". Example: an English dish name inside an Arabic line. */
export function isolate(text: string): string {
  return `⁨${text}⁩`;
}

/** A plain number in the user's language: 1,845,000. */
export function formatNumber(value: number, language: Language, fractionDigits = 0): string {
  return new Intl.NumberFormat(LOCALE[language], { minimumFractionDigits: fractionDigits, maximumFractionDigits: fractionDigits })
    .format(value);
}

/** A quantity with only the decimals it has (2, 2.5, 0.125), up to the 3 the database keeps. Why: a page that showed
 *  quantities with none wrote 0.5 kg of nuts as "1" (Corrections, 2026-12-15). */
export function formatQuantity(value: number, language: Language): string {
  const places = Number.isInteger(value) ? 0 : Number.isInteger(value * 10) ? 1 : Number.isInteger(value * 100) ? 2 : 3;
  return formatNumber(value, language, places);
}

/** A money amount always shows its currency (CLAUDE.md section 6, Multi-currency). Amounts are plain numbers, as typed
 *  (MONEY IS A NUMBER RULE): 1.5 USD is 1.5, 15000 IQD is 15000. A whole amount shows no decimals; one with a fraction
 *  shows 2 or 3 (1.50, 6,666.667), never more, since the database keeps 3. The currency code is isolated, so
 *  "1,500 IQD" keeps its order inside right-to-left text. */
export function formatMoney(amount: number, currencyCode: string, language: Language): string {
  const whole = Number.isInteger(roundMoney(amount));
  const value = new Intl.NumberFormat(LOCALE[language], { minimumFractionDigits: whole ? 0 : 2, maximumFractionDigits: whole ? 0 : 3 })
    .format(roundMoney(amount));
  return isolate(`${value} ${currencyCode}`);
}

/** The cost of ONE unit of stock (UNIT COST RULE): as formatMoney, but one below 0.01 shows up to its 6 decimals. Why: a gram of
 *  flour at $0.00036 showed as "0 USD", as if it cost nothing. */
export function formatUnitCost(cost: number, currencyCode: string, language: Language): string {
  if (cost === 0 || Math.abs(cost) >= 0.01) return formatMoney(cost, currencyCode, language);
  return isolate(`${new Intl.NumberFormat(LOCALE[language], { minimumFractionDigits: 2, maximumFractionDigits: 6 }).format(cost)} ${currencyCode}`);
}

/** An amount rounded to the 3 decimals the database keeps (MONEY IS A NUMBER RULE), for sums made on screen. Why: 0.1 + 0.2
 *  is 0.30000000000000004 in JavaScript; rounded, the screen shows and sends what the database would save. */
export function roundMoney(amount: number): number {
  return Math.round(amount * 1000) / 1000;
}

/** Arabic (٠-٩) and Persian (۰-۹) digits as 0-9, the rest of the text unchanged: what an Arabic keyboard types for a number
 *  or an id. */
export function latinDigits(text: string): string {
  return text.replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)).replace(/[۰-۹]/g, (d) => String(d.charCodeAt(0) - 0x06f0));
}

/** Outcome of checking a typed amount or quantity: either its parsed number or the exact reason it was rejected, so forms
 *  can show a specific message (e.g. NEGATIVE_VALUE, AMOUNT_DECIMALS, QUANTITY_DECIMALS, NUMBER_TOO_BIG) instead of a generic prompt. */
export type NumberCheck =
  | { ok: true; value: number }
  | { ok: false; code: "EMPTY" | "NEGATIVE_VALUE" | "AMOUNT_DECIMALS" | "QUANTITY_DECIMALS" | "NUMBER_TOO_BIG" | "INVALID" };

/** Checks what a person typed as an amount (MONEY IS A NUMBER RULE), returning the parsed value or the exact failure reason. */
export function checkAmount(text: string): NumberCheck {
  const trimmed = text.trim();
  if (!trimmed) return { ok: false, code: "EMPTY" };
  const normal = latinDigits(trimmed).replace(/٫/g, ".").replace(/[٬,\s]/g, "");
  if (/^-\d+(?:\.\d*)?$/.test(normal)) return { ok: false, code: "NEGATIVE_VALUE" };
  if (/^\d+\.\d{4,}$/.test(normal)) return { ok: false, code: "AMOUNT_DECIMALS" };
  if (!/^\d+(\.\d{0,3})?$/.test(normal)) return { ok: false, code: "INVALID" };
  const value = Number(normal);
  if (!Number.isFinite(value) || value > 1e15) return { ok: false, code: "NUMBER_TOO_BIG" };
  return { ok: true, value };
}

/** What a person typed as an amount, as a plain number (MONEY IS A NUMBER RULE), or null when it is not one. Takes the
 *  digits of every language (Arabic ١٥٠٠٠, Persian ۱۵۰۰۰). "." or "٫" is the decimal point; "," "٬" and spaces are
 *  thousands marks, so "15,000" is 15000 and "1.5" is 1.5. More than 3 decimals: null, as the database refuses them
 *  (AMOUNT_DECIMALS). */
export function parseAmount(text: string): number | null {
  const r = checkAmount(text);
  return r.ok ? r.value : null;
}

/** What the owner typed as an exchange rate (any language's digits including Arabic and Kurdish/Persian, "." or "٫" as
 *  decimal point, "," / "٬" / spaces as thousands marks), or null when blank or not a positive finite number. Unlike
 *  amounts, rates may keep more than 3 decimals (RATE PRECISION RULE). */
export function parseRate(text: string): number | null {
  const normal = latinDigits(text.trim()).replace(/٫/g, ".").replace(/[٬,\s]/g, "");
  if (!/^(?:\d+(?:\.\d*)?|\.\d+)$/.test(normal)) return null;
  const value = Number(normal);
  return Number.isFinite(value) && value > 0 ? value : null;
}

/** Checks what a person typed as a quantity (numeric(14,3)), returning the parsed value or the exact failure reason. */
export function checkQuantity(text: string): NumberCheck {
  const trimmed = text.trim();
  if (!trimmed) return { ok: false, code: "EMPTY" };
  const normal = latinDigits(trimmed).replace(/٫/g, ".");
  if (/^-\d+(?:\.\d*)?$/.test(normal)) return { ok: false, code: "NEGATIVE_VALUE" };
  if (/^\d+\.\d{4,}$/.test(normal)) return { ok: false, code: "QUANTITY_DECIMALS" };
  if (!/^\d+(\.\d{0,3})?$/.test(normal)) return { ok: false, code: "INVALID" };
  const value = Number(normal);
  if (!(value > 0)) return { ok: false, code: "NEGATIVE_VALUE" };
  if (!(value < 1e11)) return { ok: false, code: "NUMBER_TOO_BIG" };
  return { ok: true, value };
}

/** What a person typed as a quantity (every quantity column is numeric(14,3)), or null when it is not one: the digits of
 *  every language, "." or "٫" as the point, up to 3 decimals, more than 0 and below 100,000,000,000 (NUMBER LIMIT RULE).
 *  Unlike an amount, "," is refused, never a thousands mark: "1,5 kg" could mean 1.5 or 15. The text's shape is checked,
 *  never n × 1000 (owner, 2026-12-08). Why: 1.005 × 1000 is 1004.999… in a computer, so 1.005 kg was refused; Persian
 *  digits (Kurdish keyboards) were not read; and a plain Number() took "1e3" as 1000 and "0x10" as 16. */
export function parseQuantity(text: string): number | null {
  const r = checkQuantity(text);
  return r.ok ? r.value : null;
}

/** An amount as a person types it back (no thousands marks, no trailing zeros): 1.5 is "1.5", 15000 is "15000". */
export function amountText(amount: number): string {
  return String(roundMoney(amount));
}

/** A typed amount shown with thousands marks while it is typed: "15000" shows "15,000", "15.000" stays "15.000" (fifteen),
 *  so a person sees at once which one they typed (MONEY IS A NUMBER RULE: "." is always the decimal point). Every language
 *  of the app writes Western digits with "," and "." (LOCALE above). Text that is not a plain amount is left as typed. */
export function groupAmount(text: string): string {
  const [whole, ...fraction] = ungroupAmount(text).split(".");
  if (!/^\d*$/.test(whole) || fraction.length > 1) return text;
  const grouped = whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return fraction.length ? `${grouped}.${fraction[0]}` : grouped;
}

/** The amount text back without the marks groupAmount added, as the page keeps it: "15,000" is "15000". */
export function ungroupAmount(text: string): string {
  return text.replace(/,/g, "");
}

/** A percentage in the user's language, always with Western digits (0-9). */
export function formatPercent(value: number, language: Language, fractionDigits = 0): string {
  return new Intl.NumberFormat(LOCALE[language], { style: "percent", maximumFractionDigits: fractionDigits }).format(value);
}

/** A date and time in the user's language and the business's time zone (TIME RULE: every time is saved in UTC). */
export function formatDateTime(date: Date, language: Language, timeZone: string,
                               options: Intl.DateTimeFormatOptions = { dateStyle: "medium", timeStyle: "short" }): string {
  return new Intl.DateTimeFormat(dateLocale(language), { ...options, timeZone }).format(date);
}

/** How long something has waited, written the same on every page (STRICT SCREEN RULES 28): "38 min", "1 h 10", "2 d 6 h".
 *  The page's own dictionary holds the three words ("minutes", "hours", "days"), so each language writes them its own
 *  way. Why: the Kitchen wrote a two-day-old ticket as "3,229 min" and the Floor a four-day-old takeaway as "98 h 54",
 *  which a cook or a waiter cannot read at a glance (owner, 2026-12-01). */
export function elapsed(minutes: number, t: (key: string, vars?: Record<string, string | number>) => string, language: Language): string {
  const n = (x: number) => formatNumber(x, language);
  const m = Math.max(0, Math.floor(minutes));
  if (m < 60) return t("minutes", { n: n(m) });
  if (m < 24 * 60) return t("hours", { h: n(Math.floor(m / 60)), m: n(m % 60) });
  return t("days", { d: n(Math.floor(m / (24 * 60))), h: n(Math.floor((m % (24 * 60)) / 60)) });
}
