"use client";
// apps/admin/app/errors/page.tsx — Errors: what went wrong in every business, grouped by error code and business, with each
// group's last rows. Reads only. Entry only: picks the view for the screen.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useErrors } from "./errors.logic.ts";
import { ErrorsDesktop } from "./errors.view.desktop.tsx";
import { ErrorsTablet } from "./errors.view.tablet.tsx";
import { ErrorsPhone } from "./errors.view.phone.tsx";
import { withApp } from "../words.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withApp({ en, ar, syr, ku });

export default function ErrorsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useErrors(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <ErrorsPhone {...props} /> : layout === "tablet" ? <ErrorsTablet {...props} /> : <ErrorsDesktop {...props} />;
}
