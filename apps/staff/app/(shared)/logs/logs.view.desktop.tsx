// apps/staff/app/(shared)/logs/logs.view.desktop.tsx — Change history on a large screen, as designed in
// parked/apple-design/studio.html: the period and Everyone ▾ at the end of the top bar; the changes as the shared Table,
// 50 at a time, with the legend under them; the change picked in the detail column. Reads only. Props in, callbacks out.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { logsHelp } from "./logs.help.ts";
import { Legend, LogDetail, LogTable, PeriodStrip, WhoChip } from "./logs.sections.tsx";
import type { ViewProps } from "./logs.view.shared.ts";
import styles from "./logs.module.css";

export function LogsDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/logs/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={logsHelp} t={t} rtl={rtl} />} bandEnd band={<span className={styles.tools}><PeriodStrip t={t} s={s} /><WhoChip t={t} s={s} /></span>}>
      <div className={styles.page}>
        <section className={styles.main}>
          <div className={styles.tableArea}><LogTable t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <LogDetail t={t} language={language} s={s} />
      </div>
    </StaffShell>
  );
}
