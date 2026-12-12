// apps/customer/app/format.ts — how the customer pages write money, words in four languages and times: every amount
// with its place's currency (CURRENCY RULE, formatMoney), a dish's name in the reader's language or the first one written,
// and a time on the customer's own phone clock (the customer app shows the customer's own time).
import { formatMoney, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/customer";

export const money = (amount: number, c: Currency, lang: Language) => formatMoney(amount, c.code || c.symbol, lang);

/** A word in four languages: the reader's own, else the first one written. */
export function word(w: Partial<Record<Language, string>> | null | undefined, lang: Language): string {
  if (!w) return "";
  return (w[lang] && w[lang]!.trim()) || w.ar || w.en || w.ku || w.syr || "";
}

const LOCALE: Record<Language, string> = { en: "en-GB", ar: "ar-IQ-u-nu-latn", syr: "syr-u-nu-latn", ku: "ckb-IQ-u-nu-latn" };
/** "20:40" */
export const clock = (iso: string, lang: Language) => new Intl.DateTimeFormat(LOCALE[lang], { hour: "2-digit", minute: "2-digit", hour12: false }).format(new Date(iso));
/** "22 Nov 2026" */
export const day = (iso: string, lang: Language) => new Intl.DateTimeFormat(LOCALE[lang], { day: "numeric", month: "short", year: "numeric" }).format(new Date(iso));
/** "Sat 22 Nov, 21:05" */
export const dayTime = (iso: string, lang: Language) =>
  new Intl.DateTimeFormat(LOCALE[lang], { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hour12: false }).format(new Date(iso));
