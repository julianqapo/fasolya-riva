"use client";
// apps/staff/app/(restaurant)/floor/page.tsx — Floor: the restaurant's tables and takeaway bills at a glance; tapping a
// table opens its bill (sql: place, reservation; open_bill, create_place, update_place). Entry only: picks the view for
// the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useFloor } from "./floor.logic.ts";
import { FloorDesktop } from "./floor.view.desktop.tsx";
import { FloorTablet } from "./floor.view.tablet.tsx";
import { FloorPhone } from "./floor.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function FloorPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useFloor(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <FloorPhone {...props} /> : layout === "tablet" ? <FloorTablet {...props} /> : <FloorDesktop {...props} />;
}
