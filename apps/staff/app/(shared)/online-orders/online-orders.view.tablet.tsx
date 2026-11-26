// apps/staff/app/(shared)/online-orders/online-orders.view.tablet.tsx — Online orders on a tablet: held sideways, the
// list beside the open order; held upright, the list above it; touch-sized buttons. The page never scrolls; each part
// scrolls inside itself. Props in, callbacks out; no data access.
import { AppShell } from "@fasolya/ui/components/AppShell";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { onlineOrdersHelp } from "./online-orders.help.ts";
import { OrderList, RejectModal } from "./online-orders.sections.tsx";
import { DetailPanel, currentGroup, type ViewProps } from "./online-orders.view.shared.tsx";
import styles from "./online-orders.module.css";

export function OnlineOrdersTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <AppShell businessName="Riva Restaurant" nav={staffNav(t, "/online-orders/")} title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={onlineOrdersHelp} t={t} rtl={rtl} />}>
      <div className={styles.tabletSplit}>
        <div className={styles.col}><OrderList t={t} language={language} s={s} touch current={currentGroup(s)} /></div>
        <div className={styles.col}><DetailPanel t={t} language={language} s={s} touch size={2} /></div>
      </div>
      <RejectModal t={t} s={s} touch />
    </AppShell>
  );
}
