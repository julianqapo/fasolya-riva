// apps/staff/app/(shared)/logs/logs.view.desktop.tsx — Activity log on a large screen: the period switch in the top bar, the changes
// (with who and what filters) beside the picked one's detail (3 : 2); each part scrolls inside itself and folds. Reads
// only. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { logsHelp } from "./logs.help.ts";
import { Filters, LogDetail, LogList, PeriodStrip } from "./logs.sections.tsx";
import type { ViewProps } from "./logs.view.shared.ts";
import styles from "./logs.module.css";

export function LogsDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/logs/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={logsHelp} t={t} rtl={rtl} />} band={<PeriodStrip t={t} s={s} />}>
      <div className={styles.split} data-panel-row>
        <div className={styles.col}><Panel page="logs" id="list" title={t("changes")} t={t}><Filters {...p} /><LogList {...p} /></Panel></div>
        <div className={styles.col}><Panel page="logs" id="detail" title={t("detail")} t={t}><LogDetail {...p} /></Panel></div>
      </div>
    </StaffShell>
  );
}
