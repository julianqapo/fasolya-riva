"use client";
// apps/admin/app/alerts/page.tsx — Alerts: what the alert job raised, newest first; the ones shown are marked seen. Entry only:
// picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useAlerts } from "./alerts.logic.ts";
import { AlertsDesktop } from "./alerts.view.desktop.tsx";
import { AlertsTablet } from "./alerts.view.tablet.tsx";
import { AlertsPhone } from "./alerts.view.phone.tsx";
import { withApp } from "../words.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withApp({ en, ar, syr, ku });

export default function AlertsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useAlerts(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <AlertsPhone {...props} /> : layout === "tablet" ? <AlertsTablet {...props} /> : <AlertsDesktop {...props} />;
}
