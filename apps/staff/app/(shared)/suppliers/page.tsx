"use client";
// apps/staff/app/(shared)/suppliers/page.tsx — Suppliers: the business's suppliers, searched by name or email, and what is
// due to each (sql: supplier, business_supplier_summary; list_suppliers, create_supplier). A tap opens the supplier's own
// page (supplier/page.tsx), with their invoices. Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useSuppliers } from "./suppliers.logic.ts";
import { SuppliersDesktop } from "./suppliers.view.desktop.tsx";
import { SuppliersTablet } from "./suppliers.view.tablet.tsx";
import { SuppliersPhone } from "./suppliers.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function SuppliersPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useSuppliers(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <SuppliersPhone {...props} /> : layout === "tablet" ? <SuppliersTablet {...props} /> : <SuppliersDesktop {...props} />;
}
