// apps/admin/app/businesses/businesses.view.desktop.tsx — Businesses on a large screen: the type and status chips and the search
// at the end of the top bar; every business in the shared Table, 50 at a time, the legend under it; a row opens its window.
// Props in, callbacks out; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { businessesHelp } from "./businesses.help.ts";
import { BizTable, Legend, Tools, Windows } from "./businesses.sections.tsx";
import type { ViewProps } from "./businesses.view.shared.ts";
import styles from "./businesses.module.css";

export function BusinessesDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/businesses/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={businessesHelp} t={t} rtl={rtl} />} bandEnd band={<Tools t={t} s={s} />}>
      <section className={styles.main}>
        <div className={styles.tableArea}><BizTable t={t} language={language} s={s} /></div>
        <Legend t={t} language={language} s={s} />
      </section>
      <Windows t={t} language={language} s={s} touch={false} />
    </AdminShell>
  );
}
