// apps/staff/app/(shared)/customers/customers.view.phone.tsx — Customers on a phone, as designed in
// parked/apple-design/studio.html: All, Owe and Off and + Customer under the large title, the search and the customers as one
// list with its sort; a tap slides the customer in as its own screen with Back. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { customersHelp } from "./customers.help.ts";
import { AddCustomer, CustomerDetail, CustomerList, FilterStrip, SearchField, Windows } from "./customers.sections.tsx";
import type { ViewProps } from "./customers.view.shared.ts";
import styles from "./customers.module.css";

export function CustomersPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const level = s.picked !== null && s.shown.some((c) => c.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/customers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={customersHelp} t={t} rtl={rtl} />}
      band={level === 0 ? <FilterStrip t={t} language={language} s={s} /> : undefined}
      phoneActions={level === 0 ? <AddCustomer t={t} s={s} touch /> : undefined}>   {/* the page's main action under the thumb, in the phone's action bar (owner, 2026-12-06) */}
      {/* a new key slides the next level in from the reading end: the list, or the chosen customer */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><SearchField t={t} s={s} wide /><CustomerList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
          : <CustomerDetail t={t} language={language} s={s} touch back={{ rtl }} />}
      </m.div>
      <Windows t={t} language={language} s={s} touch />
    </StaffShell>
  );
}
