"use client";
// apps/customer/app/orders/page.tsx — go.fasolya.com/orders: the customer's orders and where each one is now. Signed out, it shows its own "Sign in to see …" page (gate.tsx). Entry only: picks the view for the screen and wires the logic to it.
import { Suspense } from "react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useOrders } from "./orders.logic.ts";
import { OrdersDesktop } from "./orders.view.desktop.tsx";
import { OrdersTablet } from "./orders.view.tablet.tsx";
import { OrdersPhone } from "./orders.view.phone.tsx";
import { SignedIn } from "../gate.tsx";
import { withFrame } from "../frame.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withFrame({ en, ar, syr, ku });

export default function OrdersPage() { return <SignedIn tab="orders"><Suspense><Orders /></Suspense></SignedIn>; }

function Orders() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useOrders(t);
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", lang: language, s };
  return layout === "phone" ? <OrdersPhone {...props} /> : layout === "tablet" ? <OrdersTablet {...props} /> : <OrdersDesktop {...props} />;
}
