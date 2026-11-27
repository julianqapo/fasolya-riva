// apps/staff/app/(shared)/customers/customers.view.desktop.tsx — Customers on a large screen: the list on one side, the picked customer and
// each bill they owe on beside it; each part scrolls inside itself and folds to a slim strip. Adding, changing, a
// payment and a write-off open in windows. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { customersHelp } from "./customers.help.ts";
import { AddCustomer, CustomerDetail, CustomerList, FilterStrip, Windows } from "./customers.sections.tsx";
import type { ViewProps } from "./customers.view.shared.ts";
import styles from "./customers.module.css";

export function CustomersDesktop({ t, language, rtl, s }: ViewProps) {
  const touch = false;
  return (
    <StaffShell nav={staffNav(t, "/customers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={customersHelp} t={t} rtl={rtl} />} band={<FilterStrip t={t} language={language} s={s} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}>
          <Panel page="customers" id="list" title={t("list")} t={t} footer={<AddCustomer t={t} s={s} touch={touch} />}>
            <CustomerList t={t} language={language} s={s} touch={touch} />
          </Panel>
        </div>
        <div className={styles.col}>
          <Panel page="customers" id="detail" title={t("detail")} t={t}>
            <CustomerDetail t={t} language={language} s={s} touch={touch} />
          </Panel>
        </div>
      </div>
      <Windows t={t} language={language} s={s} touch={touch} />
    </StaffShell>
  );
}
