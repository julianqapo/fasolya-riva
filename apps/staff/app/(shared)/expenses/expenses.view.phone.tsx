// apps/staff/app/(shared)/expenses/expenses.view.phone.tsx — Expenses on a phone: the kinds as a switch in the top bar, the
// expenses over the drawer (each folds to its title bar), Cash and Add expense in the bar under the thumb; every change
// opens as a sheet. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { expensesHelp } from "./expenses.help.ts";
import { DrawerPart, ExpenseList, KindStrip, PhoneActions } from "./expenses.sections.tsx";
import { ExpensesWindows } from "./expenses.windows.tsx";
import type { ViewProps } from "./expenses.view.shared.ts";
import styles from "./expenses.module.css";

export function ExpensesPhone({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/expenses/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={expensesHelp} t={t} rtl={rtl} />} band={<KindStrip t={t} language={language} s={s} />}
      phoneActions={<PhoneActions t={t} s={s} />}>
      <div className={styles.stack}>
        <Panel page="expenses" id="list" title={t("expenses")} t={t} size={3}><ExpenseList {...p} /></Panel>
        <Panel page="expenses" id="drawer" title={t("drawer")} t={t} size={2}><DrawerPart {...p} /></Panel>
      </div>
      <ExpensesWindows {...p} compact />
    </StaffShell>
  );
}
