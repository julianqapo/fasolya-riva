// apps/staff/app/(shared)/expenses/expenses.view.tablet.tsx — Expenses on a tablet, as designed in
// parked/apple-design/studio.html: Kinds and + Expense at the end of the top bar; the expenses as one list with its sort,
// 50 at a time, the legend under it; the cash drawer beside it. Every change opens its window. Props in, callbacks out.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { expensesHelp } from "./expenses.help.ts";
import { DrawerDetail, ExpenseList, Legend, TopTools } from "./expenses.sections.tsx";
import { ExpensesWindows } from "./expenses.windows.tsx";
import type { ViewProps } from "./expenses.view.shared.ts";
import styles from "./expenses.module.css";

export function ExpensesTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/expenses/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={expensesHelp} t={t} rtl={rtl} />} bandEnd band={<TopTools t={t} s={s} touch />}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><ExpenseList t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <DrawerDetail {...p} />
      </div>
      <ExpensesWindows {...p} />
    </StaffShell>
  );
}
