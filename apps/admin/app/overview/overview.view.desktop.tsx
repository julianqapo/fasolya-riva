// apps/admin/app/overview/overview.view.desktop.tsx — the Overview on a large screen: the type switch at the end of the top bar; the businesses counted across the top, the backups, alerts and shop PCs side by side under them.
// Reads only. Props in, callbacks out; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { overviewHelp } from "./overview.help.ts";
import { AlertsCard, BackupsCard, CountsCard, PcsCard, TypeStrip } from "./overview.sections.tsx";
import type { ViewProps } from "./overview.view.shared.ts";
import styles from "./overview.module.css";

export function OverviewDesktop({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: false };
  return (
    <AdminShell active="/overview/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={overviewHelp} t={t} rtl={rtl} />} bandEnd band={<TypeStrip t={t} s={s} />}>
      <div className={styles.area}>
        <div className={`${styles.grid} ${styles.desk}`}>
          <div className={styles.wide}><CountsCard {...p} /></div>
          <BackupsCard {...p} />
          <AlertsCard {...p} />
          <PcsCard {...p} />
        </div>
      </div>
    </AdminShell>
  );
}
