"use client";
// apps/staff/app/(restaurant)/dashboard/page.tsx — Dashboard: today at a glance, one card per area (sales, tables, kitchen,
// app orders, drawer, debts, stock, changes), each opening its page. Reads only, through the existing services. Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useDashboard } from "./dashboard.logic.ts";
import { DashboardDesktop } from "./dashboard.view.desktop.tsx";
import { DashboardTablet } from "./dashboard.view.tablet.tsx";
import { DashboardPhone } from "./dashboard.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function DashboardPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useDashboard();
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <DashboardPhone {...props} /> : layout === "tablet" ? <DashboardTablet {...props} /> : <DashboardDesktop {...props} />;
}
