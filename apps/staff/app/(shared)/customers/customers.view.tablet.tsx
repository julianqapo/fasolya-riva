// apps/staff/app/(shared)/customers/customers.view.tablet.tsx — Customers on a tablet, as designed in
// parked/apple-design/studio.html: All, Owe and Off, the search and + Customer at the end of the top bar; the customers as
// a touch-sized list with its sort, 50 at a time, with the legend under them; the chosen customer in the detail column.
// Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { customersHelp } from "./customers.help.ts";
import { AddCustomer, CustomerDetail, CustomerList, FilterStrip, Legend, SearchField, Windows } from "./customers.sections.tsx";
import type { ViewProps } from "./customers.view.shared.ts";
import styles from "./customers.module.css";

export function CustomersTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/customers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={customersHelp} t={t} rtl={rtl} />} bandEnd
      band={<><FilterStrip t={t} language={language} s={s} /><SearchField t={t} s={s} /><AddCustomer t={t} s={s} touch /></>}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><CustomerList t={t} language={language} s={s} rtl={rtl} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <CustomerDetail t={t} language={language} s={s} touch={true} />
      </div>
      <Windows t={t} language={language} s={s} touch={true} />
    </StaffShell>
  );
}
