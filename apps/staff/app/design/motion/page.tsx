"use client";
// apps/staff/app/design/motion/page.tsx — the motion page: every animation of ui-instructions.txt section 6 in one
// place (rows, statuses, totals, messages, fields, loading, page changes), so the owner can review them
// (deliverable 6). A preview only, like the design page. Entry only: picks the view and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useMotionDemo } from "./motion.logic.ts";
import { MotionDesktop } from "./motion.view.desktop.tsx";
import { MotionTablet } from "./motion.view.tablet.tsx";
import { MotionPhone } from "./motion.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function MotionPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useMotionDemo(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <MotionPhone {...props} /> : layout === "tablet" ? <MotionTablet {...props} /> : <MotionDesktop {...props} />;
}
