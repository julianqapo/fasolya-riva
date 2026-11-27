"use client";
// apps/staff/app/(restaurant)/kitchen/page.tsx — Kitchen: every dish still to cook, one ticket per table or takeaway order,
// live; tap a dish (or the whole ticket) when it is ready (sql: reservation_order; set_line_done). Entry only: picks the
// view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useKitchen } from "./kitchen.logic.ts";
import { KitchenDesktop } from "./kitchen.view.desktop.tsx";
import { KitchenTablet } from "./kitchen.view.tablet.tsx";
import { KitchenPhone } from "./kitchen.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function KitchenPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useKitchen(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <KitchenPhone {...props} /> : layout === "tablet" ? <KitchenTablet {...props} /> : <KitchenDesktop {...props} />;
}
