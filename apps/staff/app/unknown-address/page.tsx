"use client";
// apps/staff/app/unknown-address/page.tsx — "Page not found": where an address that is not a Fasolya app is sent
// (foo.fasolya.com; owner, 2026-11-29), by Cloudflare's redirect or by the app itself (auth-gate.tsx). Open without
// logging in, outside the business-type groups. Entry only: picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useUnknownAddress } from "./unknown-address.logic.ts";
import { UnknownAddressDesktop } from "./unknown-address.view.desktop.tsx";
import { UnknownAddressTablet } from "./unknown-address.view.tablet.tsx";
import { UnknownAddressPhone } from "./unknown-address.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function UnknownAddressPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useUnknownAddress();
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <UnknownAddressPhone {...props} /> : layout === "tablet" ? <UnknownAddressTablet {...props} />
    : <UnknownAddressDesktop {...props} />;
}
