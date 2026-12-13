// apps/staff/app/(shared)/corrections/corrections.view.tablet.tsx — Corrections on a tablet, as designed in
// parked/apple-design/studio.html: the period and the bill-number search at the end of the top bar; the online payments on no bill
// above the bills while there are some (0303); the closed bills as one list with its sort,
// 50 at a time, with the legend under it; the bill picked in the detail column. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { correctionsHelp } from "./corrections.help.ts";
import { BillList, BillDetailPart, CorrectionWindows, LatePayments, Legend, NumberSearch, PeriodStrip } from "./corrections.sections.tsx";
import type { ViewProps } from "./corrections.view.shared.ts";
import styles from "./corrections.module.css";

export function CorrectionsTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/corrections/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={correctionsHelp} t={t} rtl={rtl} />} bandEnd band={<span className={styles.tools}><PeriodStrip t={t} s={s} /><NumberSearch t={t} s={s} /></span>}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <LatePayments {...p} />
          <div className={styles.listArea}><BillList t={t} language={language} s={s} rtl={rtl} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <BillDetailPart {...p} />
      </div>
      <CorrectionWindows {...p} />
    </StaffShell>
  );
}
