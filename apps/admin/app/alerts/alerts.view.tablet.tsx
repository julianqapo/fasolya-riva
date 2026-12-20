// apps/admin/app/alerts/alerts.view.tablet.tsx — Alerts on a tablet: All or Not seen in the top bar; the alerts as one list, newest first. Reads only. Props in; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { alertsHelp } from "./alerts.help.ts";
import { AlertList, ShowStrip } from "./alerts.sections.tsx";
import type { ViewProps } from "./alerts.view.shared.ts";
import styles from "./alerts.module.css";

export function AlertsTablet({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/alerts/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={alertsHelp} t={t} rtl={rtl} />} band={<ShowStrip t={t} language={language} s={s} />}>
      <div className={styles.listArea}><AlertList t={t} language={language} s={s} rtl={rtl} /></div>
    </AdminShell>
  );
}
