// apps/staff/app/(shared)/history/history.view.tablet.tsx — Reservation history on a tablet: All / Unpaid / Paid in the top
// bar; the name search and Filters above the bills, which are one list with its sort, 50 at a time, the legend under it; the
// bill picked in the detail column. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { historyHelp } from "./history.help.ts";
import { BillDetailPart, BillList, BillOnlyLine, FiltersButton, FiltersWindow, GuestsLine, ScanButton, ScanWindow, Legend, NameSearch, StatusStrip } from "./history.sections.tsx";
import type { ViewProps } from "./history.view.shared.ts";
import styles from "./history.module.css";

export function HistoryTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <StaffShell nav={staffNav(t, "/history/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={historyHelp} t={t} rtl={rtl} />} bandEnd band={<StatusStrip t={t} s={s} />}>
      <div className={`${styles.page} ${styles.touchPage}`}>
        <section className={styles.main}>
          <BillOnlyLine {...p} /><GuestsLine t={t} s={s} />
          <div className={styles.listArea}>
            <div className={styles.searchRow}><NameSearch t={t} s={s} wide /><ScanButton {...p} /><FiltersButton {...p} /></div>
            <BillList t={t} language={language} s={s} rtl={rtl} />
          </div>
          <Legend t={t} language={language} s={s} />
        </section>
        <BillDetailPart {...p} />
      </div>
      <FiltersWindow {...p} />
      <ScanWindow {...p} />
    </StaffShell>
  );
}
