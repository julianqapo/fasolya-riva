"use client";
// apps/staff/app/(shared)/printers/page.tsx — Printers: the shop's printers by name, their paper and the menu sections each
// prints (sql: printer, menu_printer, menu; list_printers, set_printer, remove_printer, set_menu_printer,
// remove_menu_printer), and the printers the shop computer finds. Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { usePrinters } from "./printers.logic.ts";
import { PrintersDesktop } from "./printers.view.desktop.tsx";
import { PrintersTablet } from "./printers.view.tablet.tsx";
import { PrintersPhone } from "./printers.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function PrintersPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = usePrinters(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <PrintersPhone {...props} /> : layout === "tablet" ? <PrintersTablet {...props} /> : <PrintersDesktop {...props} />;
}
