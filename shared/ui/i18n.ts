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

/** One language's words: key → text. A text may hold {name} placeholders. */
export type Dictionary = Record<string, string>;

/** The locale each language formats numbers, money and dates with. Every language writes Western digits (0-9), the
 *  digits of prices, receipts and phone numbers in the shops (owner's decision, 2026-11-26; one line per language).
 *  Kurdish Sorani is ckb; Syriac has no locale of its own in browsers, so it formats like Arabic (Iraq). */
const LOCALE: Record<Language, string> = { ar: "ar-IQ-u-nu-latn", en: "en-IQ", syr: "ar-IQ-u-nu-latn", ku: "ckb-IQ-u-nu-latn" };

/** Makes the t() function for one language and one business type.
 *  A word that differs by type is looked up as "<key>.<type>" first (place.restaurant = "Table", place.hotel =
 *  "Room"), then as "<key>". A missing key shows the key itself, never an empty space, and is reported in
 *  development; i18n-check.test.ts makes sure none is missing. */
export function createTranslator(dictionary: Dictionary, businessType?: string,
                                 onMissing: (key: string) => void = () => {}) {
  return function t(key: string, vars?: Record<string, string | number>): string {
    const text = (businessType !== undefined ? dictionary[`${key}.${businessType}`] : undefined) ?? dictionary[key];
    if (text === undefined) { onMissing(key); return key; }
    return vars ? text.replace(/\{(\w+)\}/g, (all, name: string) => (name in vars ? String(vars[name]) : all)) : text;
  };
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

/** A money amount always shows its currency (CLAUDE.md section 6, Multi-currency). Amounts are stored in the
 *  currency's smallest unit (CURRENCY RULE), so 150 with 2 decimal places is 1.50. The currency code is isolated, so
 *  "1,500 IQD" keeps its order inside right-to-left text. */
export function formatMoney(amountInSmallestUnit: number, currencyCode: string, decimalPlaces: number,
                            language: Language): string {
  const value = formatNumber(amountInSmallestUnit / 10 ** decimalPlaces, language, decimalPlaces);
  return isolate(`${value} ${currencyCode}`);
}

/** What a person typed as an amount, in the currency's smallest unit (CURRENCY RULE), or null when it is not one.
 *  Takes the digits of every language (Arabic ١٥٠٠٠, Persian ۱۵۰۰۰) and the Arabic separators (٫ ٬). With 0 decimal
 *  places (IQD) every "." "," or space is a thousands mark, so "15.000" and "15,000" are both 15000; with decimals,
 *  "." or "٫" is the decimal point and "," a thousands mark. More decimals than the currency has: null. */
export function parseAmount(text: string, decimalPlaces: number): number | null {
  const plain = text.trim()
    .replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)).replace(/[۰-۹]/g, (d) => String(d.charCodeAt(0) - 0x06f0))
    .replace(/٫/g, ".").replace(/[٬\s]/g, ",");
  const normal = decimalPlaces === 0 ? plain.replace(/[.,]/g, "") : plain.replace(/,/g, "");
  if (!/^\d+(\.\d*)?$/.test(normal)) return null;
  const [whole, fraction = ""] = normal.split(".");
  if (fraction.length > decimalPlaces) return null;
  const value = Number(whole) * 10 ** decimalPlaces + Number(fraction.padEnd(decimalPlaces, "0") || 0);
  return Number.isSafeInteger(value) ? value : null;
}

/** An amount in the smallest unit as a person types it back (no thousands marks): 150 with 2 decimals is "1.50". */
export function amountText(amountInSmallestUnit: number, decimalPlaces: number): string {
  return decimalPlaces === 0 ? String(amountInSmallestUnit) : (amountInSmallestUnit / 10 ** decimalPlaces).toFixed(decimalPlaces);
}

/** A date and time in the user's language and the business's time zone (TIME RULE: every time is saved in UTC). */
export function formatDateTime(date: Date, language: Language, timeZone: string,
                               options: Intl.DateTimeFormatOptions = { dateStyle: "medium", timeStyle: "short" }): string {
  return new Intl.DateTimeFormat(LOCALE[language], { ...options, timeZone }).format(date);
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
