// apps/staff/app/(shared)/corrections/corrections.view.phone.tsx — Corrections on a phone, as designed in
// parked/apple-design/studio.html: the period under the large title, the online payments on no bill while there are some (0303),
// the bill-number search and the bills as one list with
// its sort; a tap slides the bill in as its own screen with Back; every correction opens as a sheet.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { correctionsHelp } from "./corrections.help.ts";
import { BillDetailPart, BillList, CorrectionWindows, LatePayments, NumberSearch, PeriodStrip } from "./corrections.sections.tsx";
import type { ViewProps } from "./corrections.view.shared.ts";
import styles from "./corrections.module.css";

export function CorrectionsPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  const level = s.picked !== null && s.rows.some((b) => b.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/corrections/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={correctionsHelp} t={t} rtl={rtl} />} band={level === 0 ? <PeriodStrip t={t} s={s} /> : undefined}>
      {/* a new key slides the next level in from the reading end: the list, or the bill picked */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          // no Legend line on the phone: the count above the list already says it (owner, 2026-12-07)
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><LatePayments {...p} /><NumberSearch t={t} s={s} wide /><BillList t={t} language={language} s={s} rtl={rtl} chosen={false} /></div>
          : <BillDetailPart {...p} back={{ rtl }} />}
      </m.div>
      <CorrectionWindows {...p} />
    </StaffShell>
  );
}
