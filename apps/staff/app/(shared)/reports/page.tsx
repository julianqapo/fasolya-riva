"use client";
// apps/staff/app/(shared)/reports/page.tsx — Reports: the sales of a period, the money now per currency and the month-ends
// (sql: reservation, business_summary, monthly_business_summary_snapshot). Reads only. Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useReports } from "./reports.logic.ts";
import { ReportsDesktop } from "./reports.view.desktop.tsx";
import { ReportsTablet } from "./reports.view.tablet.tsx";
import { ReportsPhone } from "./reports.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function ReportsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useReports(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <ReportsPhone {...props} /> : layout === "tablet" ? <ReportsTablet {...props} /> : <ReportsDesktop {...props} />;
}
