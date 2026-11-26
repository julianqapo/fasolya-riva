// apps/staff/app/(shared)/online-orders/online-orders.view.desktop.tsx — Online orders on a large screen: the waiting
// orders on one side, the open order beside them with Reject and Approve always in view; the page never scrolls, each
// side scrolls inside itself. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { onlineOrdersHelp } from "./online-orders.help.ts";
import { OrderList, RejectModal } from "./online-orders.sections.tsx";
import { DetailPanel, currentGroup, type ViewProps } from "./online-orders.view.shared.tsx";
import styles from "./online-orders.module.css";

export function OnlineOrdersDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <AppShell businessName="Riva Restaurant" nav={staffNav(t, "/online-orders/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={onlineOrdersHelp} t={t} rtl={rtl} />}>
      <div className={styles.split}>
        <div className={styles.col}><OrderList t={t} language={language} s={s} touch={false} current={currentGroup(s)} /></div>
        <div className={styles.col}><DetailPanel t={t} language={language} s={s} touch={false} size={1} /></div>
      </div>
      <RejectModal t={t} s={s} touch={false} />
    </AppShell>
  );
}
