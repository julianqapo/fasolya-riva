"use client";
// apps/admin/app/businesses/page.tsx — Businesses: every business of every type, its status and its months; an admin adds a
// paid month by hand (until the payment gateway exists) or takes one back. Entry only: picks the view for the screen.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useBusinesses } from "./businesses.logic.ts";
import { BusinessesDesktop } from "./businesses.view.desktop.tsx";
import { BusinessesTablet } from "./businesses.view.tablet.tsx";
import { BusinessesPhone } from "./businesses.view.phone.tsx";
import { withApp } from "../words.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withApp({ en, ar, syr, ku });

export default function BusinessesPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useBusinesses(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <BusinessesPhone {...props} /> : layout === "tablet" ? <BusinessesTablet {...props} /> : <BusinessesDesktop {...props} />;
}
