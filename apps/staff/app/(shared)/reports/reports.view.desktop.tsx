// apps/staff/app/(shared)/reports/reports.view.desktop.tsx — Reports on a large screen, as designed in
// parked/apple-design/studio.html: the period at the end of the top bar; the four cards, then "At each month's end" as the
// shared Table, 50 at a time. Reads only. Props in; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { reportsHelp } from "./reports.help.ts";
import { refused, Cards, MonthTable, PeriodStrip } from "./reports.sections.tsx";
import type { ViewProps } from "./reports.view.shared.ts";
import styles from "./reports.module.css";

export function ReportsDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/reports/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={reportsHelp} t={t} rtl={rtl} />} bandEnd band={<PeriodStrip t={t} s={s} />}>
      <div className={styles.body}>
        <Cards t={t} language={language} s={s} touch={false} />
        {!refused(s) && <>
        <section className={styles.months}>
          <div className={styles.sec}>{t("months")}</div>
          <div className={styles.tableArea}><MonthTable t={t} language={language} s={s} /></div>
        </section>
        </>}
      </div>
    </StaffShell>
  );
}
