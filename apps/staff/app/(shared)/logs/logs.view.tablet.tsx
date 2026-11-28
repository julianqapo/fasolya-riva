// apps/staff/app/(shared)/logs/logs.view.tablet.tsx — Change history on a tablet, as designed in
// parked/apple-design/studio.html: the period and Everyone ▾ at the end of the top bar; the changes as one list with its
// sort, 50 at a time, the legend under it; the change picked beside it. Reads only. Props in, callbacks out.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { logsHelp } from "./logs.help.ts";
import { Legend, LogDetail, LogList, PeriodStrip, WhoChip } from "./logs.sections.tsx";
import type { ViewProps } from "./logs.view.shared.ts";
import styles from "./logs.module.css";

export function LogsTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/logs/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={logsHelp} t={t} rtl={rtl} />} bandEnd band={<span className={styles.tools}><PeriodStrip t={t} s={s} /><WhoChip t={t} s={s} /></span>}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <div className={styles.listArea}><LogList t={t} language={language} s={s} rtl={rtl} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <LogDetail t={t} language={language} s={s} />
      </div>
    </StaffShell>
  );
}
