"use client";
// apps/staff/app/(shared)/insights/page.tsx — Insights (0355, ADVANCED REPORTS RULE): the stock forecast, where to buy each
// product, the waste, the profit of each item and the busy hours (sql: insight_forecast, insight_suppliers, insight_waste,
// insight_profit, insight_busy_hours). Reads only. Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useInsights } from "./insights.logic.ts";
import { InsightsDesktop } from "./insights.view.desktop.tsx";
import { InsightsTablet } from "./insights.view.tablet.tsx";
import { InsightsPhone } from "./insights.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function InsightsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useInsights(t, language);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <InsightsPhone {...props} /> : layout === "tablet" ? <InsightsTablet {...props} /> : <InsightsDesktop {...props} />;
}
