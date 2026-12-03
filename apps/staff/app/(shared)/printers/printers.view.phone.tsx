// apps/staff/app/(shared)/printers/printers.view.phone.tsx — Printers on a phone, as designed in
// parked/apple-design/studio.html: the printers as one list with its sort and the legend under it; a tap slides the
// printer in as its own screen with Back and its switches. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { printersHelp } from "./printers.help.ts";
import { ForgetWindow, Legend, NameWindow, PrinterDetail, PrinterList } from "./printers.sections.tsx";
import type { ViewProps } from "./printers.view.shared.ts";
import styles from "./printers.module.css";

export function PrintersPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  const level = s.picked !== null && s.rows.some((r) => r.hardwareId === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/printers/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={printersHelp} t={t} rtl={rtl} />}>
      {/* a new key slides the next level in from the reading end: the list, or the printer picked */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <><div className={`${styles.listArea} ${styles.phoneArea}`}><PrinterList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
            <Legend {...p} /></>
          : <PrinterDetail {...p} back={{ rtl }} />}
      </m.div>
      <NameWindow {...p} />
      <ForgetWindow {...p} />
    </StaffShell>
  );
}
