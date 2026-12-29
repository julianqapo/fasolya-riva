"use client";
// apps/staff/app/(shared)/suppliers/supplier/page.tsx — a supplier's own page (/suppliers/supplier/?id=12; owner, 2026-12-14):
// what you owe them, their invoices coloured by state (overdue, not paid, paid) with a filter and every column sortable, and
// the invoice tapped beside them (sql: supplier, invoice, business_supplier_summary; list_supplier_invoices,
// set_invoice_due_date, create_invoice). Opened from Suppliers (../page.tsx). Entry only.
import { Suspense } from "react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useSupplier } from "./supplier.logic.ts";
import { SupplierDesktop } from "./supplier.view.desktop.tsx";
import { SupplierTablet } from "./supplier.view.tablet.tsx";
import { SupplierPhone } from "./supplier.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

function SupplierScreen() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useSupplier(t, language);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <SupplierPhone {...props} /> : layout === "tablet" ? <SupplierTablet {...props} /> : <SupplierDesktop {...props} />;
}

export default function SupplierPage() {
  return <Suspense><SupplierScreen /></Suspense>;
}
