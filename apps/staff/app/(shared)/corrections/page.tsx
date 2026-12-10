"use client";
// apps/staff/app/(shared)/corrections/page.tsx — Corrections: fix a bill that is already closed (sql: reservation and its
// lines and money rows; list_closed_bills, refund_bill, return_items, correct_transaction). Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useCorrections } from "./corrections.logic.ts";
import { CorrectionsDesktop } from "./corrections.view.desktop.tsx";
import { CorrectionsTablet } from "./corrections.view.tablet.tsx";
import { CorrectionsPhone } from "./corrections.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function CorrectionsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useCorrections(t, language);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <CorrectionsPhone {...props} /> : layout === "tablet" ? <CorrectionsTablet {...props} /> : <CorrectionsDesktop {...props} />;
}
