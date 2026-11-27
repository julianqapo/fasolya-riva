// apps/staff/app/(restaurant)/dashboard/dashboard.view.desktop.tsx — Dashboard on a large screen, as designed in
// parked/apple-design/studio.html: today's cards on the page's grey, as many to a row as fit, the latest changes across the
// width. Each card opens its page. Reads only. Props in, callbacks out; no data access.
import { StaffShell } from "../../staff-shell.tsx";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { staffNav } from "../../../business-types/nav.ts";
import { dashboardHelp } from "./dashboard.help.ts";
import { Cards } from "./dashboard.sections.tsx";
import type { ViewProps } from "./dashboard.view.shared.ts";
import styles from "./dashboard.module.css";

export function DashboardDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <StaffShell nav={staffNav(t, "/dashboard/")} title={t("title")} subtitle={t("subtitle")} t={t} headerActions={<HelpButton help={dashboardHelp} t={t} rtl={rtl} />}>
      <div className={`${styles.page} ${styles.desktop}`}><Cards t={t} language={language} rtl={rtl} s={s} /></div>
    </StaffShell>
  );
}
