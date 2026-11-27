// apps/staff/app/(shared)/expenses/expenses.view.desktop.tsx — Expenses on a large screen: the kinds as a switch in the top bar, the
// expenses beside the drawer (3 : 2); each part scrolls inside itself and folds to a slim strip. Every change opens its
// window. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { expensesHelp } from "./expenses.help.ts";
import { DrawerActions, DrawerPart, ExpenseActions, ExpenseList, KindStrip } from "./expenses.sections.tsx";
import { ExpensesWindows } from "./expenses.windows.tsx";
import type { ViewProps } from "./expenses.view.shared.ts";
import styles from "./expenses.module.css";

export function ExpensesDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/expenses/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={expensesHelp} t={t} rtl={rtl} />} band={<KindStrip t={t} language={language} s={s} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}><Panel page="expenses" id="list" title={t("expenses")} t={t} footer={<ExpenseActions {...p} />}><ExpenseList {...p} /></Panel></div>
        <div className={styles.col}><Panel page="expenses" id="drawer" title={t("drawer")} t={t} footer={<DrawerActions {...p} />}><DrawerPart {...p} /></Panel></div>
      </div>
      <ExpensesWindows {...p} />
    </StaffShell>
  );
}
