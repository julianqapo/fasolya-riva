// apps/staff/app/(shared)/reports/reports.view.phone.tsx — Reports on a phone, as designed in
// parked/apple-design/studio.html: the period under the large title; the four cards two by two, then the month-ends as one
// list with its sort, scrolling inside itself. Reads only. Props in; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { reportsHelp } from "./reports.help.ts";
import { refused, Cards, MonthList, PeriodStrip } from "./reports.sections.tsx";
import type { ViewProps } from "./reports.view.shared.ts";
import styles from "./reports.module.css";

export function ReportsPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/reports/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={reportsHelp} t={t} rtl={rtl} />} band={<PeriodStrip t={t} s={s} />}>
      <div className={`${styles.body} ${styles.phoneBody}`}>
        <Cards t={t} language={language} s={s} touch />
        {!refused(s) && <>
        <div className={styles.listArea}><MonthList t={t} language={language} s={s} /></div>
        </>}
      </div>
    </StaffShell>
  );
}
