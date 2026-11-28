// apps/staff/app/(shared)/customers/customers.view.desktop.tsx — Customers on a large screen, as designed in
// parked/apple-design/studio.html: All, Owe and Off, the search and + Customer at the end of the top bar; the customers as
// the shared Table, 50 at a time, with the legend under them; the chosen customer in the detail column.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { customersHelp } from "./customers.help.ts";
import { AddCustomer, CustomerDetail, CustomerTable, FilterStrip, Legend, SearchField, Windows } from "./customers.sections.tsx";
import type { ViewProps } from "./customers.view.shared.ts";
import styles from "./customers.module.css";

export function CustomersDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/customers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={customersHelp} t={t} rtl={rtl} />} bandEnd
      band={<><FilterStrip t={t} language={language} s={s} /><SearchField t={t} s={s} /><AddCustomer t={t} s={s} /></>}>
      <div className={styles.page}>
        <section className={styles.main}>
          <div className={styles.tableArea}><CustomerTable t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <CustomerDetail t={t} language={language} s={s} touch={false} />
      </div>
      <Windows t={t} language={language} s={s} touch={false} />
    </StaffShell>
  );
}
