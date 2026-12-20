// apps/admin/app/alerts/alerts.view.desktop.tsx — Alerts on a large screen: All or Not seen at the end of the top bar; the alerts
// in the shared Table, newest first, 50 at a time, the legend under it. Reads only. Props in; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { alertsHelp } from "./alerts.help.ts";
import { AlertTable, Legend, ShowStrip } from "./alerts.sections.tsx";
import type { ViewProps } from "./alerts.view.shared.ts";
import styles from "./alerts.module.css";

export function AlertsDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/alerts/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={alertsHelp} t={t} rtl={rtl} />} bandEnd band={<ShowStrip t={t} language={language} s={s} />}>
      <section className={styles.main}>
        <div className={styles.tableArea}><AlertTable t={t} language={language} s={s} /></div>
        <Legend t={t} language={language} s={s} />
      </section>
    </AdminShell>
  );
}
