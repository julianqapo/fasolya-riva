"use client";
// apps/staff/app/(shared)/expenses/page.tsx — Expenses: what the business spends that is not a supplier invoice, its kinds,
// and the cash drawer (cash per currency, the staff's tips, cash put in or taken out) (sql: expenditure_type,
// expenditure, business_summary, add_take_money; create_expenditure_type, update_expenditure_type, record_expenditure,
// cancel_expenditure, record_add_take_money, cancel_add_take_money). Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useExpenses } from "./expenses.logic.ts";
import { ExpensesDesktop } from "./expenses.view.desktop.tsx";
import { ExpensesTablet } from "./expenses.view.tablet.tsx";
import { ExpensesPhone } from "./expenses.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function ExpensesPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useExpenses(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <ExpensesPhone {...props} /> : layout === "tablet" ? <ExpensesTablet {...props} /> : <ExpensesDesktop {...props} />;
}
