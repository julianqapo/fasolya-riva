"use client";
// apps/admin/app/overview/page.tsx — the Overview: every business counted, the backups, the alerts and the shop PCs at a glance.
// Reads only. Entry only: picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useOverview } from "./overview.logic.ts";
import { OverviewDesktop } from "./overview.view.desktop.tsx";
import { OverviewTablet } from "./overview.view.tablet.tsx";
import { OverviewPhone } from "./overview.view.phone.tsx";
import { withApp } from "../words.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withApp({ en, ar, syr, ku });

export default function OverviewPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useOverview();
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <OverviewPhone {...props} /> : layout === "tablet" ? <OverviewTablet {...props} /> : <OverviewDesktop {...props} />;
}
