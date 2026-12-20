// apps/admin/app/words.ts — the admin app's own words (app/i18n/: the side menu, the shell, the new-code window, the
// error words of the admin functions, the names of business types, statuses and alert kinds) added to a page's words, so
// the shell and the page speak with one t() (CLAUDE.md section 6: all text from i18n/), as the customer app's withFrame.
import type { Dictionary, Language } from "@fasolya/ui/i18n";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

export const APP_WORDS: Record<Language, Dictionary> = { en, ar, syr, ku };

export function withApp(page: Record<Language, Dictionary>): Record<Language, Dictionary> {
  return { en: { ...APP_WORDS.en, ...page.en }, ar: { ...APP_WORDS.ar, ...page.ar }, syr: { ...APP_WORDS.syr, ...page.syr }, ku: { ...APP_WORDS.ku, ...page.ku } };
}
