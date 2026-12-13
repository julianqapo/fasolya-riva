// apps/staff/app/(shared)/history/history.view.desktop.tsx — Reservation history on a large screen: All / Unpaid / Paid, the
// name search and Filters at the end of the top bar; every bill as the shared Table, 50 at a time, with the legend under it;
// the bill picked in the detail column. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { historyHelp } from "./history.help.ts";
import { BillDetailPart, BillTable, BillOnlyLine, FiltersButton, FiltersWindow, GuestsLine, ScanButton, ScanWindow, Legend, NameSearch, StatusStrip } from "./history.sections.tsx";
import type { ViewProps } from "./history.view.shared.ts";
import styles from "./history.module.css";

export function HistoryDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <StaffShell nav={staffNav(t, "/history/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={historyHelp} t={t} rtl={rtl} />} bandEnd
      band={<span className={styles.tools}><StatusStrip t={t} s={s} /><NameSearch t={t} s={s} /><ScanButton {...p} /><FiltersButton {...p} /></span>}>
      <div className={styles.page}>
        <section className={styles.main}>
          <BillOnlyLine {...p} /><GuestsLine t={t} s={s} />
          <div className={styles.tableArea}><BillTable t={t} language={language} s={s} /></div>
          <Legend t={t} language={language} s={s} />
        </section>
        <BillDetailPart {...p} />
      </div>
      <FiltersWindow {...p} />
      <ScanWindow {...p} />
    </StaffShell>
  );
}
