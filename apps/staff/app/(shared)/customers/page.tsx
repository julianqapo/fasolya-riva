"use client";
// apps/staff/app/(shared)/customers/page.tsx — Customers: the business's own customers and what each still owes, per bill;
// add or change one, take a debt payment, write a debt off (sql: business_customer, reservation_transaction;
// find_or_create_business_customer, update_business_customer, record_debt_payment, write_off_debt). Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useCustomers } from "./customers.logic.ts";
import { CustomersDesktop } from "./customers.view.desktop.tsx";
import { CustomersTablet } from "./customers.view.tablet.tsx";
import { CustomersPhone } from "./customers.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function CustomersPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useCustomers(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <CustomersPhone {...props} /> : layout === "tablet" ? <CustomersTablet {...props} /> : <CustomersDesktop {...props} />;
}
