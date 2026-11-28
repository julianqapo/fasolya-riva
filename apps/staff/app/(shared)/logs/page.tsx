"use client";
// apps/staff/app/(shared)/logs/page.tsx — Change history: who changed what and when (sql: log, staff). Reads only; each login
// sees the rows the LOG READ RULE allows. Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useLogs } from "./logs.logic.ts";
import { LogsDesktop } from "./logs.view.desktop.tsx";
import { LogsTablet } from "./logs.view.tablet.tsx";
import { LogsPhone } from "./logs.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function LogsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useLogs(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <LogsPhone {...props} /> : layout === "tablet" ? <LogsTablet {...props} /> : <LogsDesktop {...props} />;
}
