// apps/staff/app/(shared)/expenses/expenses.view.desktop.tsx — Expenses on a large screen, as designed in
// parked/apple-design/studio.html: Kinds and + Expense at the end of the top bar; the expenses as the shared Table, 50 at a
// time, with the legend under them; the cash drawer in the detail column. Every change opens its window. Props in,
// callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { expensesHelp } from "./expenses.help.ts";
import { DrawerDetail, ExpenseTable, Legend, TopTools } from "./expenses.sections.tsx";
import { ExpensesWindows } from "./expenses.windows.tsx";
import type { ViewProps } from "./expenses.view.shared.ts";
import styles from "./expenses.module.css";

export function ExpensesDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/expenses/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={expensesHelp} t={t} rtl={rtl} />} bandEnd band={<TopTools t={t} s={s} />}>
      <div className={styles.page}>
        <section className={styles.main}>
          <div className={styles.tableArea}><ExpenseTable t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <DrawerDetail {...p} />
      </div>
      <ExpensesWindows {...p} />
    </StaffShell>
  );
}
