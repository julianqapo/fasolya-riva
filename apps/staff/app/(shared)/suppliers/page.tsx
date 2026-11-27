"use client";
// apps/staff/app/(shared)/suppliers/page.tsx — Suppliers: the business's suppliers and what is due to each, their invoices,
// the stock received on an invoice and the money paid on it (sql: supplier, business_supplier_summary, invoice,
// product_finish, invoice_transaction; create_supplier, update_supplier, create_invoice, receive_stock,
// record_invoice_payment, cancel_invoice_transaction, set_discount, remove_discount). Entry only.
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
  const s = useSuppliers(t, language);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <SuppliersPhone {...props} /> : layout === "tablet" ? <SuppliersTablet {...props} /> : <SuppliersDesktop {...props} />;
}
