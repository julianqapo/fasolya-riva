// apps/staff/app/(shared)/online-orders/online-orders.view.phone.tsx — Online orders on a phone, as designed in
// parked/apple-design/studio.html: the filter under the large title and the waiting orders as one list; a tap slides the
// order in as its own screen, with Back, its dishes, and Reject and Approve under the thumb. Props in, callbacks out; no
// data access.
import { m } from "motion/react";
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { staffNav } from "../../../business-types/nav.ts";
import { onlineOrdersHelp } from "./online-orders.help.ts";
import { FilterStrip, OrderDetail, OrderList, RejectModal } from "./online-orders.sections.tsx";
import type { ViewProps } from "./online-orders.view.shared.tsx";
import styles from "./online-orders.module.css";

export function OnlineOrdersPhone({ t, language, rtl, s }: ViewProps) {
  const reduce = useReduceMotion();
  const o = s.selectedOrder;
  const level = o ? 1 : 0;
  return (
    <StaffShell nav={staffNav(t, "/online-orders/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={onlineOrdersHelp} t={t} rtl={rtl} />} band={level === 0 ? <FilterStrip t={t} language={language} s={s} /> : undefined}>
      {/* a new key slides the next level in from the reading end: the list, or the chosen order */}
      <m.div key={level} className={styles.level} initial={{ opacity: 0, x: reduce ? 0 : (rtl ? -28 : 28) }} animate={{ opacity: 1, x: 0 }}
        transition={{ duration: 0.22 }}>
        {level === 0
          ? <div className={`${styles.listArea} ${styles.phoneArea}`}><OrderList t={t} language={language} s={s} rtl={rtl} chosen={null} /></div>
          : <OrderDetail t={t} language={language} s={s} touch o={o} back={{ rtl }} />}
      </m.div>
      <RejectModal t={t} s={s} touch />
    </StaffShell>
  );
}
