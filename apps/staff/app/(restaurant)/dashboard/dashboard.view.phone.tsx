// apps/staff/app/(restaurant)/dashboard/dashboard.view.phone.tsx — Dashboard on a phone: today's summary as cards two to a row; the cards scroll inside their part.
// Each card opens its page. Reads only. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Panel } from "@fasolya/ui/components/Panel";
import { staffNav } from "../../../business-types/nav.ts";
import { dashboardHelp } from "./dashboard.help.ts";
import { Cards, RefreshButton } from "./dashboard.sections.tsx";
import type { ViewProps } from "./dashboard.view.shared.ts";
import styles from "./dashboard.module.css";

export function DashboardPhone({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/dashboard/")} title={t("title")} subtitle={t("subtitle")} t={t} headerActions={<HelpButton help={dashboardHelp} t={t} rtl={rtl} />}>
      <Panel page="dashboard" id="today" tone="canvas" title={t("today")} t={t} collapsible={false} actions={<RefreshButton t={t} s={s} touch={true} />}>
        <div className={styles.wrap}><Cards t={t} language={language} rtl={rtl} s={s} /></div>
      </Panel>
    </StaffShell>
  );
}
