"use client";
// apps/staff/app/(shared)/history/page.tsx — Reservation history: every bill of the business, open or closed, filtered and
// read in full (sql: list_bill_history, list_bill_guests; a bill's items and money through bills.bill). Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useHistory } from "./history.logic.ts";
import { HistoryDesktop } from "./history.view.desktop.tsx";
import { HistoryTablet } from "./history.view.tablet.tsx";
import { HistoryPhone } from "./history.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function HistoryPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useHistory();
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <HistoryPhone {...props} /> : layout === "tablet" ? <HistoryTablet {...props} /> : <HistoryDesktop {...props} />;
}
