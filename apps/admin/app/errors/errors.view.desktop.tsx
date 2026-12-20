// apps/admin/app/errors/errors.view.desktop.tsx — Errors on a large screen: the period, the severity and the search at the end of
// the top bar; the groups in the shared Table, 50 at a time, the legend under it; a row opens its last rows. Props in; no data access.
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { AdminShell } from "../admin-shell.tsx";
import { errorsHelp } from "./errors.help.ts";
import { ErrTable, GroupWindow, Legend, Tools } from "./errors.sections.tsx";
import type { ViewProps } from "./errors.view.shared.ts";
import styles from "./errors.module.css";

export function ErrorsDesktop({ t, language, rtl, s }: ViewProps) {
  return (
    <AdminShell active="/errors/" title={t("title")} subtitle={t("subtitle")} t={t}
      headerActions={<HelpButton help={errorsHelp} t={t} rtl={rtl} />} bandEnd band={<Tools t={t} s={s} />}>
      <section className={styles.main}>
        <div className={styles.tableArea}><ErrTable t={t} language={language} s={s} /></div>
        <Legend t={t} language={language} s={s} />
      </section>
      <GroupWindow t={t} language={language} s={s} touch={false} />
    </AdminShell>
  );
}
