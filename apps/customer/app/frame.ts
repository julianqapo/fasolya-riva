// apps/customer/app/frame.ts — the customer app's own words (app/i18n/: the frame's tabs, Back, the bell and scan, and
// the menu and order parts' words) added to
// a page's words, so the frame and the page speak with one t() (CLAUDE.md section 6: all text from i18n/).
import type { Dictionary, Language } from "@fasolya/ui/i18n";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

export const APP_WORDS: Record<Language, Dictionary> = { en, ar, syr, ku };

export function withFrame(page: Record<Language, Dictionary>): Record<Language, Dictionary> {
  return { en: { ...APP_WORDS.en, ...page.en }, ar: { ...APP_WORDS.ar, ...page.ar }, syr: { ...APP_WORDS.syr, ...page.syr }, ku: { ...APP_WORDS.ku, ...page.ku } };
}

/** A page that shows a menu and an order (menu-parts.tsx): their words are in the same app-wide dictionary. */
export const withMenu = withFrame;
