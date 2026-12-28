// apps/staff/app/(shared)/expenses/expenses.view.phone.tsx — Expenses on a phone, as designed in
// parked/apple-design/studio.html: Expenses or Drawer, Kinds and + Expense under the large title; the expenses as one list
// with its sort, or the cash drawer, sliding from one to the other; every change opens as a sheet. Props in, callbacks out.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { expensesHelp } from "./expenses.help.ts";
import { AddExpense, DrawerDetail, ExpenseList, PartStrip, TopTools } from "./expenses.sections.tsx";
import { ExpensesWindows } from "./expenses.windows.tsx";
import type { ViewProps } from "./expenses.view.shared.ts";
import styles from "./expenses.module.css";

export function ExpensesPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/expenses/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={expensesHelp} t={t} rtl={rtl} />} band={<><PartStrip t={t} s={s} /><TopTools t={t} s={s} add={false} touch /></>}
      phoneActions={s.part === 0 ? <AddExpense t={t} s={s} touch /> : undefined}>   {/* the page's main action under the thumb, in the phone's action bar (owner, 2026-12-06) */}
      {/* a new key slides the chosen part in from the reading end */}
      <m.div key={s.part} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {s.part === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><ExpenseList t={t} language={language} s={s} /></div>
          : <DrawerDetail {...p} />}
      </m.div>
      <ExpensesWindows {...p} compact />
    </StaffShell>
  );
}
