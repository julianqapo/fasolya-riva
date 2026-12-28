// apps/staff/app/(shared)/online-orders/online-orders.view.tablet.tsx — Online orders on a tablet, as designed in
// parked/apple-design/studio.html: Waiting / Approved, and All, Table, Takeaway and Delivery, at the end of the top bar; the waiting orders as one
// rounded list, touch-sized, with the legend under it; the chosen order (the oldest until one is tapped) in the detail column with
// Reject and Approve. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { onlineOrdersHelp } from "./online-orders.help.ts";
import { ApprovedList, ApprovedDetail, ApprovedLegend, CancelOrderWindow, ViewStrip } from "./online-orders.approved.tsx";
import { ConflictCards, FilterStrip, Legend, OrderDetail, OrderList, RejectModal } from "./online-orders.sections.tsx";
import { current, type ViewProps } from "./online-orders.view.shared.tsx";
import styles from "./online-orders.module.css";

export function OnlineOrdersTablet({ t, language, rtl, s }: ViewProps) {
  const o = current(s);
  return (
    <StaffShell nav={staffNav(t, "/online-orders/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={onlineOrdersHelp} t={t} rtl={rtl} />} bandEnd
      band={<span className={styles.tools}><ViewStrip t={t} s={s} />{s.view === "waiting" && <FilterStrip t={t} language={language} s={s} />}</span>}>
      <m.div key={s.view} className={styles.level} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.18 }}>
        {s.view === "waiting" ? (
          <div className={`${styles.page} ${styles.touchPage}`}>
            <section className={styles.main}>
              <div className={styles.listArea}><div className={styles.listGroups}><ConflictCards t={t} language={language} s={s} touch={true} />
                <OrderList t={t} language={language} s={s} rtl={rtl} chosen={o?.orderGroup ?? ""} touch /></div></div>
              <Legend t={t} language={language} s={s} />
            </section>
            <OrderDetail t={t} language={language} s={s} touch={true} o={o} />
          </div>
        ) : (
          <div className={`${styles.page} ${styles.touchPage}`}>
            <section className={styles.main}>
              <div className={styles.listArea}><ApprovedList t={t} language={language} s={s} rtl={rtl} /></div>
              <ApprovedLegend t={t} language={language} s={s} />
            </section>
            <ApprovedDetail t={t} language={language} s={s} touch={true} />
          </div>
        )}
      </m.div>
      <RejectModal t={t} s={s} touch={true} />
      <CancelOrderWindow t={t} language={language} s={s} touch={true} />
    </StaffShell>
  );
}
