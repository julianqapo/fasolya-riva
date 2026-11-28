"use client";
// apps/customer/app/[slug]/page.tsx — a place's own page, go.fasolya.com/<organization_slug> (a QR code, a shared link):
// open to anyone, signed in or not; its menu and ordering. A business type the customer app does not show yet says so
// (business-types/index.ts). Entry only: picks the view for the screen and wires the logic to it.
import { use } from "react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { usePlacePage } from "./[slug].logic.ts";
import { PlaceDesktop } from "./[slug].view.desktop.tsx";
import { PlaceTablet } from "./[slug].view.tablet.tsx";
import { PlacePhone } from "./[slug].view.phone.tsx";
import { withMenu } from "../frame.ts";
import { useNow } from "../now.logic.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withMenu({ en, ar, syr, ku });

export default function PlacePage({ params }: { params: Promise<{ slug: string }> }) {
  const { slug } = use(params);
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = usePlacePage(decodeURIComponent(slug).toLowerCase(), t);
  const now = useNow();
  const seat = now.seat && now.seat.idBusiness === s.o.place?.id ? now.seat : null;   // you sit here: your table is one tap away
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", lang: language, s, seat };
  return layout === "phone" ? <PlacePhone {...props} /> : layout === "tablet" ? <PlaceTablet {...props} /> : <PlaceDesktop {...props} />;
}
