"use client";
// apps/staff/app/design/page.tsx — the design page: shows the shared design (themes, shell, buttons, the modal, help)
// so the owner can check it in every layout and language (ui-instructions.txt deliverables 5 and 6). Entry only:
// picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useDesign } from "./design.logic.ts";
import { DesignDesktop } from "./design.view.desktop.tsx";
import { DesignTablet } from "./design.view.tablet.tsx";
import { DesignPhone } from "./design.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function DesignPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useDesign();
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <DesignPhone {...props} /> : layout === "tablet" ? <DesignTablet {...props} /> : <DesignDesktop {...props} />;
}
