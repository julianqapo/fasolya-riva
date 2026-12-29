"use client";
// apps/staff/app/(restaurant)/bill/page.tsx — Bill: one table's or takeaway order's bill (/bill/?id=12): its items, sent to
// the kitchen from a dish picker, its discount, payments and closing (sql: reservation, reservation_order,
// reservation_transaction; send_order, cancel_order_line, set_discount, record_payment, cancel_transaction, close_bill).
// Entry only: picks the view for the screen and wires the logic to it.
import { Suspense } from "react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useBill } from "./bill.logic.ts";
import { BillDesktop } from "./bill.view.desktop.tsx";
import { BillTablet } from "./bill.view.tablet.tsx";
import { BillPhone } from "./bill.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

function BillScreen() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useBill(t, language);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <BillPhone {...props} /> : layout === "tablet" ? <BillTablet {...props} /> : <BillDesktop {...props} />;
}

export default function BillPage() {
  return <Suspense><BillScreen /></Suspense>;
}
