"use client";
// apps/admin/app/settings/page.tsx — the admin app's Settings: its admins, where the alert emails go, this device's notifications
// and what every admin did. Entry only: picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useSettings } from "./settings.logic.ts";
import { SettingsDesktop } from "./settings.view.desktop.tsx";
import { SettingsTablet } from "./settings.view.tablet.tsx";
import { SettingsPhone } from "./settings.view.phone.tsx";
import { withApp } from "../words.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withApp({ en, ar, syr, ku });

export default function SettingsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useSettings(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <SettingsPhone {...props} /> : layout === "tablet" ? <SettingsTablet {...props} /> : <SettingsDesktop {...props} />;
}
