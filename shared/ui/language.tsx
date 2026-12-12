"use client";
// shared/ui/language.tsx — the user's language while the app runs: switching it at once (lang and dir on <html>, no
// reload), and the t() function pages use, with the shared words and the business type (CLAUDE.md section 6).
import { createContext, useContext, useEffect, useMemo, useSyncExternalStore, type ReactNode } from "react";
import { useStored } from "./stored.ts";
import { applyLanguage, createTranslator, DEFAULT_LANGUAGE, deviceLanguage, LANGUAGES, type Dictionary, type Language } from "./i18n.ts";
import { STORAGE } from "./boot.ts";
import en from "./i18n/en.json" with { type: "json" };
import ar from "./i18n/ar.json" with { type: "json" };
import syr from "./i18n/syr.json" with { type: "json" };
import ku from "./i18n/ku.json" with { type: "json" };

const SHARED: Record<Language, Dictionary> = { en, ar, syr, ku };

/** shopPc: the app runs on a shop PC's address, so words with a ".shop_pc" form use it (createTranslator). */
type LanguageValue = { language: Language; businessType?: string; shopPc?: boolean; setLanguage: (l: Language) => void };
const LanguageContext = createContext<LanguageValue | null>(null);

/** `fixed`: the language the page's address names (the website's fasolya.com/en/); it is shown whatever this browser
 *  remembers, and choosing another still remembers it and calls `onChoose`, which moves to that language's address. */
export function LanguageProvider({ businessType, shopPc = false, fixed, onChoose, children }: {
  businessType?: string; shopPc?: boolean; fixed?: Language; onChoose?: (l: Language) => void; children: ReactNode;
}) {
  // nothing chosen yet on this device: the device's own language when the app has it, else Arabic (deviceLanguage)
  const [stored, store] = useStored(STORAGE.language, DEFAULT_LANGUAGE, fromDevice);
  const language: Language = fixed ?? (stored in LANGUAGES ? (stored as Language) : DEFAULT_LANGUAGE);
  // same as the theme: only once the remembered language is known (boot.ts drew it before the first frame)
  const hydrated = useSyncExternalStore(() => () => {}, () => true, () => false);
  useEffect(() => { if (hydrated) applyLanguage(document.documentElement, language); }, [hydrated, language]);
  const value = useMemo<LanguageValue>(() => ({
    language, businessType, shopPc,
    setLanguage(l) {
      store(l);
      // the text cross-fades in 200ms while the layout mirrors, instead of jumping (ui-instructions.txt section 6)
      if (!document.documentElement.hasAttribute("data-reduce-motion") && !matchMedia("(prefers-reduced-motion: reduce)").matches)
        document.querySelector("main")?.animate([{ opacity: 0.25 }, { opacity: 1 }], { duration: 200, easing: "ease-out" });
      onChoose?.(l);
    },
  }), [language, businessType, shopPc, onChoose, store]);
  return <LanguageContext.Provider value={value}>{children}</LanguageContext.Provider>;
}

const fromDevice = () => deviceLanguage(navigator.languages);

export function useLanguage(): LanguageValue {
  const v = useContext(LanguageContext);
  if (!v) throw new Error("useLanguage needs <LanguageProvider> around the app");
  return v;
}

/** t() for one page: the page's own words (its i18n/ folder) first, then the shared words. */
export function useT(page?: Record<Language, Dictionary>) {
  const { language, businessType, shopPc } = useLanguage();
  return useMemo(() => createTranslator({ ...SHARED[language], ...(page?.[language] ?? {}) }, businessType,
    (key) => { if (process.env.NODE_ENV !== "production") console.warn(`[i18n] missing "${key}" in ${language}`); }, shopPc, language),
  [language, businessType, shopPc, page]);
}
