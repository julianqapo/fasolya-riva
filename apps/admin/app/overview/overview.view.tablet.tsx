// apps/admin/app/overview/overview.view.tablet.tsx — the Overview on a tablet: the type switch in the top bar; the counts across the top, the other cards two by two.
// Reads only. Props in, callbacks out; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { overviewHelp } from "./overview.help.ts";
import { AlertsCard, BackupsCard, CountsCard, PcsCard, TypeStrip } from "./overview.sections.tsx";
import type { ViewProps } from "./overview.view.shared.ts";
import styles from "./overview.module.css";

export function OverviewTablet({ t, language, rtl, s }: ViewProps) {
  const p = { t, language, s, touch: true };
  return (
    <AdminShell active="/overview/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={overviewHelp} t={t} rtl={rtl} />} band={<TypeStrip t={t} s={s} />}>
      <div className={styles.area}>
        <div className={`${styles.grid} ${styles.tab}`}>
          <div className={styles.wide}><CountsCard {...p} /></div>
          <BackupsCard {...p} />
          <AlertsCard {...p} />
          <PcsCard {...p} />
        </div>
      </div>
    </AdminShell>
  );
}
