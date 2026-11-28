// apps/customer/app/frame.ts — the frame's own words (frame-i18n/: the tabs, Back, greetings, the frame's help) added to
// a page's words, so the frame and the page speak with one t() (CLAUDE.md section 6: all text from i18n/).
import type { Dictionary, Language } from "@fasolya/ui/i18n";
import en from "./frame-i18n/en.json";
import ar from "./frame-i18n/ar.json";
import syr from "./frame-i18n/syr.json";
import ku from "./frame-i18n/ku.json";

const FRAME: Record<Language, Dictionary> = { en, ar, syr, ku };

export function withFrame(page: Record<Language, Dictionary>): Record<Language, Dictionary> {
  return { en: { ...FRAME.en, ...page.en }, ar: { ...FRAME.ar, ...page.ar }, syr: { ...FRAME.syr, ...page.syr }, ku: { ...FRAME.ku, ...page.ku } };
}
