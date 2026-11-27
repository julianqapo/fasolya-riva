"use client";
// apps/staff/app/(shared)/settings/page.tsx — Settings: the business's currencies and their rates, and closing the
// business (sql: currency, exchange_rate; add_currency, update_currency, delete_currency, set_exchange_rate,
// close_business). Owner only. Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useSettings } from "./settings.logic.ts";
import { SettingsDesktop } from "./settings.view.desktop.tsx";
import { SettingsTablet } from "./settings.view.tablet.tsx";
import { SettingsPhone } from "./settings.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function SettingsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useSettings(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <SettingsPhone {...props} /> : layout === "tablet" ? <SettingsTablet {...props} /> : <SettingsDesktop {...props} />;
}
