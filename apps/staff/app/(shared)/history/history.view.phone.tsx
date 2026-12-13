// apps/staff/app/(shared)/history/history.view.phone.tsx — Reservation history on a phone: All / Unpaid / Paid under the large
// title; the name search and Filters, then the bills as one list with its sort; a tap slides the bill in as its own screen with
// Back; Filters opens as a sheet.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { historyHelp } from "./history.help.ts";
import { BillDetailPart, BillList, BillOnlyLine, FiltersButton, FiltersWindow, GuestsLine, ScanButton, ScanWindow, NameSearch, StatusStrip } from "./history.sections.tsx";
import type { ViewProps } from "./history.view.shared.ts";
import styles from "./history.module.css";

export function HistoryPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const p = { t, language, s, touch: true };
  const level = s.picked !== null && s.rows.some((b) => b.id === s.picked) ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/history/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={historyHelp} t={t} rtl={rtl} />} band={level === 0 ? <StatusStrip t={t} s={s} /> : undefined}>
      {/* a new key slides the next level in from the reading end: the list, or the bill picked */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}>
              <BillOnlyLine {...p} /><GuestsLine t={t} s={s} />
              <div className={styles.searchRow}><NameSearch t={t} s={s} wide /><ScanButton {...p} /><FiltersButton {...p} /></div>
              <BillList t={t} language={language} s={s} rtl={rtl} chosen={false} />
            </div>
          : <BillDetailPart {...p} back={{ rtl }} />}
      </m.div>
      <FiltersWindow {...p} />
      <ScanWindow {...p} />
    </StaffShell>
  );
}
