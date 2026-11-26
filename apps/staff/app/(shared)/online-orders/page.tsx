"use client";
// apps/staff/app/(shared)/online-orders/page.tsx — Online orders: staff approve or reject the orders customers send from
// the app (reservation_order_pending; approve_online_order_cloud). Every business type that takes app orders uses it
// (business-types/<type>.ts). Entry only: picks the view for the screen and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useOnlineOrders } from "./online-orders.logic.ts";
import { OnlineOrdersDesktop } from "./online-orders.view.desktop.tsx";
import { OnlineOrdersTablet } from "./online-orders.view.tablet.tsx";
import { OnlineOrdersPhone } from "./online-orders.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function OnlineOrdersPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useOnlineOrders(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <OnlineOrdersPhone {...props} /> : layout === "tablet" ? <OnlineOrdersTablet {...props} /> : <OnlineOrdersDesktop {...props} />;
}
