// apps/staff/app/(shared)/customers/customers.view.phone.tsx — Customers on a phone: the list over the picked customer
// (each folds to its title bar; picking one opens it), Add customer in the bar under the thumb; every change opens as a
// sheet. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { customersHelp } from "./customers.help.ts";
import { AddCustomer, CustomerDetail, CustomerList, FilterStrip, Windows } from "./customers.sections.tsx";
import type { ViewProps } from "./customers.view.shared.ts";
import styles from "./customers.module.css";

export function CustomersPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/customers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={customersHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}
      phoneActions={<AddCustomer t={t} s={s} touch />}>
      <div className={styles.stack}>
        <Panel page="customers" id="list" title={t("list")} t={t} size={2}>
          <CustomerList t={t} language={language} s={s} touch />
        </Panel>
        <Panel page="customers" id="detail" title={t("detail")} t={t} size={3}>
          <CustomerDetail t={t} language={language} s={s} touch />
        </Panel>
      </div>
      <Windows t={t} language={language} s={s} touch />
    </StaffShell>
  );
}
