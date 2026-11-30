"use client";
// apps/staff/app/setup/page.tsx — the shop PC's setup page (CLAUDE.md section 2, Installation and pairing): a staff member
// asks for this PC, the owner approves it, and the PC copies the business. The shop PC opens it until it is ready.
// Outside the business-type groups: before the owner approves it the PC does not know its business. Entry only: picks the
// view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useSetup } from "./setup.logic.ts";
import { SetupDesktop } from "./setup.view.desktop.tsx";
import { SetupTablet } from "./setup.view.tablet.tsx";
import { SetupPhone } from "./setup.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function SetupPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useSetup();
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <SetupPhone {...props} /> : layout === "tablet" ? <SetupTablet {...props} /> : <SetupDesktop {...props} />;
}
