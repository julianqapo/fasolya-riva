"use client";
// apps/customer/app/orders/history/page.tsx — go.fasolya.com/orders/history (the History tab): every place the customer
// visited and what they had. Under orders/, a name already reserved (SLUG RULE), so no business link can hide it.
// Signed out, it shows its own "Sign in to see …" page (gate.tsx). Entry only: picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useHistory } from "./history.logic.ts";
import { HistoryDesktop } from "./history.view.desktop.tsx";
import { HistoryTablet } from "./history.view.tablet.tsx";
import { HistoryPhone } from "./history.view.phone.tsx";
import { SignedIn } from "../../gate.tsx";
import { withFrame } from "../../frame.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withFrame({ en, ar, syr, ku });

export default function HistoryPage() { return <SignedIn tab="history"><History /></SignedIn>; }

function History() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useHistory();
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", lang: language, s };
  return layout === "phone" ? <HistoryPhone {...props} /> : layout === "tablet" ? <HistoryTablet {...props} /> : <HistoryDesktop {...props} />;
}
