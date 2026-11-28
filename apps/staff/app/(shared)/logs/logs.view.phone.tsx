// apps/staff/app/(shared)/logs/logs.view.phone.tsx — Change history on a phone, as designed in
// parked/apple-design/studio.html: the period and Everyone ▾ under the large title, the changes as one list with its sort;
// a tap slides the change in as its own screen with Back. Reads only. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { logsHelp } from "./logs.help.ts";
import { LogDetail, LogList, PeriodStrip, WhoChip } from "./logs.sections.tsx";
import type { ViewProps } from "./logs.view.shared.ts";
import styles from "./logs.module.css";

export function LogsPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const level = s.picked !== null && s.rows.some((x) => x.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/logs/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={logsHelp} t={t} rtl={rtl} />} band={level === 0 ? <><PeriodStrip t={t} s={s} /><WhoChip t={t} s={s} /></> : undefined}>
      {/* a new key slides the next level in from the reading end: the list, or the change picked */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><LogList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
          : <LogDetail t={t} language={language} s={s} back={{ rtl }} />}
      </m.div>
    </StaffShell>
  );
}
